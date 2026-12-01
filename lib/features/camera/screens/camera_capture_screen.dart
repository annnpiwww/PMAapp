import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:camera/camera.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../../core/constants/tiket_colors.dart';
import '../../../core/widgets/tiket/tiket.dart';
import '../../../core/services/theme_service.dart';
import '../../../core/utils/verification_code.dart';
import '../../../core/utils/share_helper.dart';
import '../../../core/widgets/app_file_image.dart';
import '../../../core/utils/timemark_formatter.dart';
import '../../../core/utils/image_watermark_processor.dart';
import '../../../core/utils/web_bytes/web_bytes.dart';
import '../../../core/utils/web_photo_store/web_photo_store.dart';
import '../../../data/models/submission_model.dart';
import '../../../data/models/template_model.dart';
import '../../../data/models/watermark_config.dart';
import '../../../data/repositories/auth_repository.dart';
import '../../../data/repositories/template_repository.dart';
import '../../../data/repositories/submission_repository.dart';
import '../../../data/services/ai_vision_service.dart';
import '../../../data/services/location_service.dart';
import '../../../data/services/branch_service.dart';
import '../../../data/services/whatsapp_report_service.dart';
import '../../../data/services/absensi_setup_service.dart';
import '../../../data/services/storage_service.dart';
import '../../../data/services/secure_time_service.dart';
import '../../../data/services/notification_service.dart';
import '../../../data/services/daily_task_service.dart';
import '../widgets/interactive_watermark.dart';
import '../widgets/ios_pwa_install_modal.dart';
import '../../history/screens/gallery_screen.dart';
import '../../locations/widgets/location_picker_modal.dart';
import '../../maintenance/widgets/maintenance_setup_dialog.dart';
import '../../../data/models/attendance_record.dart';
import '../../templates/widgets/absensi_kategori_dialog.dart';
import '../widgets/daily_pulang_bottom_sheet.dart';
import '../../../data/models/user_model.dart';
import '../models/camera_aspect_ratio.dart';
import '../widgets/tactical_optical_frame_painter.dart';
import '../widgets/camera_drawer.dart';
import '../widgets/camera_ratio_picker_modal.dart';
import '../widgets/camera_timer_picker_modal.dart';
import '../widgets/template_quick_picker_modal.dart';

// Re-export so external consumers and tests importing camera_capture_screen.dart keep working
export '../models/camera_aspect_ratio.dart';
export '../widgets/tactical_optical_frame_painter.dart';
export '../widgets/camera_drawer.dart';

class CameraCaptureScreen extends StatefulWidget {
  const CameraCaptureScreen({super.key});

  @override
  State<CameraCaptureScreen> createState() => _CameraCaptureScreenState();
}

class _CameraCaptureScreenState extends State<CameraCaptureScreen>
    with WidgetsBindingObserver {
  late TemplateModel _selectedTemplate;

  // Real Camera Controller
  List<CameraDescription> _cameras = [];
  CameraController? _cameraController;
  bool _isCameraInitialized = false;
  int _selectedCameraIndex = 0;

  LocationResult? _location;
  bool _isProcessingAI = false;
  int _captureStep =
      0; // 1=Memproses foto,2=Mengirim ke AI,3=Sedang diverifikasi,4=Verifikasi selesai
  Completer<AiVerificationResult>? _aiBypassCompleter;

  // Watermark Customization State (Persisted)
  WatermarkConfig _watermarkConfig = const WatermarkConfig();

  // Active Location Tags
  PosLocation _activePos = LocationService.currentPos;

  // NOTE: Data absensi (kategori, standby, shift, tipe, pulang) dikelola di
  // AbsensiSetupService (diisi di halaman SOP). Tidak ada state lokal lagi
  // agar tidak ada 2 sumber kebenaran.

  // Camera Settings State
  FlashMode _flashMode = FlashMode.off;

  // Aspect Ratio Selector (Default: 3:4 portrait standard)
  CameraAspectRatio _aspectRatio = CameraAspectRatio.ratio3x4;
  int _timerSeconds = 0;
  int _countdownValue = 0;
  bool _isCountingDown = false;
  Timer? _countdownTimer;
  Timer? _liveAttendanceTimer;

  // Tap-to-Focus visual feedback state
  Offset? _focusPoint;
  bool _showFocusRing = false;
  Timer? _focusRingTimer;

  // Cached frame dimensions for aspect ratio matching
  double _lastFrameW = 0.0;
  double _lastFrameH = 0.0;

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    final templates = TemplateRepository.instance.templates;
    _selectedTemplate = templates.isNotEmpty
        ? templates.first
        : TemplateRepository.defaultTemplates.first;

    _activePos = LocationService.currentPos;
    _timerSeconds = StorageService.getCameraTimerSeconds();
    if (_timerSeconds != 0 && _timerSeconds != 3 && _timerSeconds != 5) {
      _timerSeconds = 0;
      StorageService.saveCameraTimerSeconds(0);
    }

    // Load persisted watermark configuration
    final savedConfig = StorageService.getWatermarkConfig();
    _watermarkConfig = savedConfig;

    // Pastikan badgeTag dari cabang lain tidak menempel di watermark cabang aktif
    final otherBranchTags = BranchService.otherBranchLocationTags;
    if (otherBranchTags.contains(
      _watermarkConfig.badgeTag.trim().toUpperCase(),
    )) {
      _watermarkConfig = _watermarkConfig.copyWith(
        badgeTag: _activePos.locationTag,
        badgeColor: _activePos.tagColor,
      );
      StorageService.saveWatermarkConfig(_watermarkConfig);
    }

    // Minta izin kamera & lokasi langsung di frame pertama UI muncul,
    // lalu init kamera & lokasi setelah izin diberikan (tidak perlu pancing
    // tombol switch kamera lagi).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Shift tersimpan bisa basi dari hari sebelumnya; layar kamera selalu
      // menampilkan shift auto-detect kalau tidak ada sesi aktif.
      AbsensiSetupService.instance.resetStaleShift();
      _requestInitialPermissionsAndInit();
      _refreshDailyTasksBadge();
      IosPwaInstallModal.checkAndShowPrompt(context);
    });

    TemplateRepository.instance.addListener(_onTemplateRepoChange);
    SubmissionRepository.instance.addListener(_onSubmissionRepoChange);
    AbsensiSetupService.instance.addListener(_onAbsensiSetupChange);
    BranchService.instance.addListener(_onBranchChange);

    // honey: 1s tick refreshes clock/attendance pill only; guard mounted and active to avoid rebuild after dispose. If cheap, wrap pill in ValueListenableBuilder to avoid full setState.
    _liveAttendanceTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_liveAttendanceTimer?.isActive != true) return;
      if (_liveAttendanceTimer!.tick % 1 == 0) setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    TemplateRepository.instance.removeListener(_onTemplateRepoChange);
    SubmissionRepository.instance.removeListener(_onSubmissionRepoChange);
    AbsensiSetupService.instance.removeListener(_onAbsensiSetupChange);
    BranchService.instance.removeListener(_onBranchChange);
    _countdownTimer?.cancel();
    _liveAttendanceTimer?.cancel();
    _focusRingTimer?.cancel();
    _cameraController?.dispose();
    super.dispose();
  }

  void _handleTapToFocus(Offset localPos, double frameW, double frameH) {
    if (frameW <= 0 || frameH <= 0) return;
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;

    final dx = (localPos.dx / frameW).clamp(0.0, 1.0);
    final dy = (localPos.dy / frameH).clamp(0.0, 1.0);

    try {
      controller.setFocusMode(FocusMode.auto);
      controller.setFocusPoint(Offset(dx, dy));
      controller.setExposurePoint(Offset(dx, dy));
    } catch (_) {}

    setState(() {
      _focusPoint = localPos;
      _showFocusRing = true;
    });

    _focusRingTimer?.cancel();
    _focusRingTimer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) {
        setState(() => _showFocusRing = false);
      }
    });
  }

  void _startTimedCapture() {
    if (_isCountingDown || _isProcessingAI) return;
    if (_timerSeconds <= 0) {
      _handleCapturePhoto();
      return;
    }
    setState(() {
      _isCountingDown = true;
      _countdownValue = _timerSeconds;
    });
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_countdownValue <= 1) {
        timer.cancel();
        setState(() {
          _isCountingDown = false;
          _countdownValue = 0;
        });
        _handleCapturePhoto();
      } else {
        setState(() => _countdownValue -= 1);
      }
    });
  }

  void _cancelTimer() {
    _countdownTimer?.cancel();
    if (mounted && _isCountingDown) {
      setState(() {
        _isCountingDown = false;
        _countdownValue = 0;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final CameraController? cameraController = _cameraController;
    if (cameraController == null || !cameraController.value.isInitialized) {
      return;
    }
    // Hanya dispose kamera saat aplikasi benar-benar di background (paused),
    // bukan saat sekadar ada dialog/modal muncul (inactive).
    if (state == AppLifecycleState.paused) {
      cameraController.dispose();
    } else if (state == AppLifecycleState.resumed) {
      unawaited(SecureTimeService.syncNetworkTime());
      _initCamera();
      _checkGpsServiceAndPrompt();
      _fetchLocation();
      _refreshDailyTasksBadge();
    }
  }

  DateTime? _lastDailyTasksBadgeRefreshTime;

  void _refreshDailyTasksBadge() {
    final now = DateTime.now();
    if (_lastDailyTasksBadgeRefreshTime != null &&
        now.difference(_lastDailyTasksBadgeRefreshTime!) <
            const Duration(seconds: 4)) {
      return;
    }
    _lastDailyTasksBadgeRefreshTime = now;

    final user = AuthRepository.instance.currentUser;
    if (user?.role != UserRole.petugas) return;

    // Aktifkan realtime listener SSE dan polling background otomatis
    DailyTaskService.startRealtimeListener(teknisiNama: user!.nama);

    final todayStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    DailyTaskService.getTasksForTeknisi(
          tanggal: todayStr,
          teknisiNama: user.nama,
        )
        .then((tasks) {
          if (mounted) {
            final pending = tasks.where((t) => !t.isCompleted).length;
            DailyTaskService.updatePendingCount(pending);
            NotificationService.instance.showDailyTasksNotification(
              tasks: tasks,
            );
          }
        })
        .catchError((_) {});
  }

  Future<void> _initCamera() async {
    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) return;

      if (_cameraController != null) {
        try {
          await _cameraController!.dispose();
        } catch (_) {}
        _cameraController = null;
      }

      final presets = [
        ResolutionPreset.max,
        ResolutionPreset.ultraHigh,
        ResolutionPreset.veryHigh,
        ResolutionPreset.high,
        ResolutionPreset.medium,
      ];

      CameraController? initializedController;
      for (final preset in presets) {
        try {
          final controller = CameraController(
            _cameras[_selectedCameraIndex],
            preset,
            enableAudio: false,
            imageFormatGroup: ImageFormatGroup.jpeg,
          );
          await controller.initialize();
          initializedController = controller;
          break;
        } catch (err) {
          debugPrint('[CameraCaptureScreen] Failed preset $preset: $err');
        }
      }

      if (initializedController == null) {
        debugPrint('[CameraCaptureScreen] All camera presets failed');
        return;
      }

      final controller = initializedController;
      _cameraController = controller;
      try {
        await controller.setFlashMode(_flashMode);
      } catch (_) {}

      // Enable continuous Auto-Focus (AF) and Auto-Exposure (AE) so the
      // viewfinder stays sharp and well-exposed like a stock camera app.
      try {
        await controller.setFocusMode(FocusMode.auto);
      } catch (_) {}
      try {
        await controller.setExposureMode(ExposureMode.auto);
      } catch (_) {}

      // Lock the AF/AE regions to the screen center initially so the
      // subject is in focus the instant the preview appears.
      try {
        final previewSize =
            controller.value.previewSize ?? const Size(720, 1280);
        await controller.setFocusPoint(const Offset(0.5, 0.5));
        await controller.setExposurePoint(const Offset(0.5, 0.5));
        // silence unused previewSize warning
        assert(previewSize.width > 0);
      } catch (_) {}

      try {
        final minZoom = await controller.getMinZoomLevel();
        await controller.setZoomLevel(minZoom);
      } catch (_) {}

      if (mounted) {
        setState(() {
          _isCameraInitialized = true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isCameraInitialized = false;
        });
      }
    }
  }

  Future<void> _toggleCameraFlip() async {
    if (_cameras.length < 2) return;
    _selectedCameraIndex = (_selectedCameraIndex + 1) % _cameras.length;
    await _cameraController?.dispose();
    _isCameraInitialized = false;
    setState(() {});
    await _initCamera();
  }

  Future<void> _toggleFlash() async {
    if (_cameraController == null || !_isCameraInitialized) return;
    // WebKit (semua browser di iPhone/iPad) tidak mendukung constraint
    // 'torch', jadi flash tidak bisa dinyalakan dari halaman web.
    if (kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      _showFlashUnsupportedMessage();
      return;
    }
    FlashMode nextMode;
    switch (_flashMode) {
      case FlashMode.off:
        nextMode = FlashMode.auto;
        break;
      case FlashMode.auto:
        nextMode = FlashMode.always;
        break;
      case FlashMode.always:
        nextMode = FlashMode.torch;
        break;
      case FlashMode.torch:
        nextMode = FlashMode.off;
        break;
    }

    try {
      await _cameraController!.setFlashMode(nextMode);
      setState(() {
        _flashMode = nextMode;
      });
    } catch (_) {
      _showFlashUnsupportedMessage();
    }
  }

  void _showFlashUnsupportedMessage() {
    if (!mounted) return;
    final bool isIosBrowser =
        kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 4),
          content: Text(
            isIosBrowser
                ? 'iPhone tidak mengizinkan flash dinyalakan dari browser. '
                      'Nyalakan flash di aplikasi Kamera HP, atau pakai APK BSS di Android.'
                : 'Lampu kilat tidak bisa diaktifkan di perangkat ini.',
          ),
        ),
      );
  }

  void _onTemplateRepoChange() {
    if (!mounted) return;
    final templates = TemplateRepository.instance.templates;
    if (templates.isNotEmpty &&
        !templates.any((t) => t.id == _selectedTemplate.id)) {
      setState(() {
        _selectedTemplate = templates.first;
      });
    } else {
      setState(() {});
    }
  }

  void _onSubmissionRepoChange() {
    if (mounted) setState(() {});
  }

  void _onAbsensiSetupChange() {
    if (mounted) setState(() {});
  }

  void _onBranchChange() {
    if (!mounted) return;
    setState(() {
      _activePos = LocationService.currentPos;
      _watermarkConfig = _watermarkConfig.copyWith(
        badgeTag: _activePos.locationTag,
        badgeColor: _activePos.tagColor,
      );
    });
  }

  Future<void> _fetchLocation() async {
    final loc = await LocationService.getCurrentLocation();
    if (mounted) {
      setState(() {
        _location = loc;
      });
    }
  }

  bool get _isAbsensiMode =>
      _selectedTemplate.jenis == TemplateCategory.absensi;

  bool get _isAbsensiMockLocation =>
      _isAbsensiMode && (_location?.isMockLocation ?? false);

  bool get _isAbsensiNoGpsFix =>
      _isAbsensiMode &&
      !_isAbsensiMockLocation &&
      (_location == null ||
          !_location!.isGpsEnabled ||
          _location!.isFallback ||
          _location!.isDefaultFallback ||
          (_location!.lat == 0.0 && _location!.lng == 0.0));

  bool get _isAbsensiShutterBlocked =>
      _isAbsensiMockLocation || _isAbsensiNoGpsFix;

  String? get _absensiShutterBlockMessage {
    if (_isAbsensiMockLocation) {
      return 'Lokasi palsu terdeteksi. Matikan aplikasi lokasi palsu.';
    }
    if (_isAbsensiNoGpsFix) {
      return 'GPS belum mengunci. Pindah ke area terbuka lalu coba lagi.';
    }
    return null;
  }

  bool _isGpsDialogShowing = false;

  Future<bool> _checkGpsServiceAndPrompt({bool forceShow = false}) async {
    if (kIsWeb) return true;
    try {
      final isEnabled = await LocationService.isGpsServiceEnabled();
      if (!isEnabled) {
        if (!_isGpsDialogShowing && mounted) {
          _showGpsMandatoryDialog();
        }
        return false;
      } else {
        if (_isGpsDialogShowing && mounted) {
          Navigator.of(context, rootNavigator: true).pop();
          _isGpsDialogShowing = false;
        }
        return true;
      }
    } catch (_) {
      return true;
    }
  }

  void _showGpsMandatoryDialog() {
    if (_isGpsDialogShowing || !mounted) return;
    _isGpsDialogShowing = true;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          backgroundColor: TiketColors.dark.dialog,
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: TiketColors.dark.dangerTint,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.location_off_rounded,
                  color: TiketColors.dark.danger,
                  size: 24,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'GPS Wajib Aktif',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                    fontFamily: 'Figtree',
                  ),
                ),
              ),
            ],
          ),
          content: const Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'GPS ponsel belum aktif.',
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.white70,
                  height: 1.4,
                ),
              ),
              SizedBox(height: 10),
              Text(
                'Aktifkan GPS ponsel untuk mencatat lokasi absen.',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.amberAccent,
                  height: 1.4,
                ),
              ),
            ],
          ),
          actionsAlignment: MainAxisAlignment.spaceBetween,
          actions: [
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white70,
                side: const BorderSide(color: Colors.white30),
              ),
              onPressed: () async {
                final active = await LocationService.isGpsServiceEnabled();
                if (active) {
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  _isGpsDialogShowing = false;
                  _fetchLocation();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('GPS sudah aktif.'),
                        backgroundColor: Colors.green,
                        duration: Duration(seconds: 2),
                      ),
                    );
                  }
                } else {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'GPS masih mati. Nyalakan lokasi di pengaturan.',
                        ),
                        backgroundColor: Colors.red,
                        duration: Duration(seconds: 2),
                      ),
                    );
                  }
                }
              },
              child: const Text('Cek Ulang'),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: TiketColors.dark.primary,
                foregroundColor: TiketColors.dark.onPrimary,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(Icons.settings_rounded, size: 18),
              onPressed: () async {
                await LocationService.openLocationSettings();
              },
              label: const Text(
                'Aktifkan GPS',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    ).then((_) {
      _isGpsDialogShowing = false;
    });
  }

  Future<void> _requestInitialPermissionsAndInit() async {
    // Pada platform Web (Safari iOS PWA / Chrome), permission dikelola langsung oleh
    // browser API (navigator.mediaDevices & navigator.geolocation).
    // permission_handler tidak mendukung state browser dan selalu mengembalikan false,
    // sehingga memunculkan dialog 'Izin Diperlukan' palsu.
    if (kIsWeb || LocationService.hasTestLocationOverride) {
      _loadLocationInBackground();
      await _initCamera();
      return;
    }

    // Minta izin secara batch agar Android OS menampilkan dialog izin berurutan (carousel)
    // tanpa race condition atau memaksa user force-close antar dialog permission.
    try {
      await [
        Permission.camera,
        Permission.location,
        Permission.notification,
      ].request();
    } catch (_) {}

    // Periksa apakah izin penting sudah di-acc
    try {
      final cameraGranted = await Permission.camera.isGranted;
      final locationGranted = await Permission.location.isGranted;

      if ((!cameraGranted || !locationGranted) && mounted) {
        _showPermissionRequiredDialog();
      }
    } catch (_) {}

    // Periksa apakah GPS aktif
    if (mounted) {
      await _checkGpsServiceAndPrompt();
    }

    // Inisialisasi lokasi di background
    _loadLocationInBackground();

    // Langsung init kamera agar viewfinder menyala instan
    await _initCamera();
  }

  void _showPermissionRequiredDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(Icons.security_rounded, color: TiketColors.dark.primary, size: 24),
            const SizedBox(width: 8),
            const Text(
              'Izin Diperlukan',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: const Text(
          'Aplikasi perlu izin Kamera, Lokasi (GPS), dan Notifikasi.\n\n'
          'Izinkan semua akses agar aplikasi bisa digunakan.',
          style: TextStyle(fontSize: 13, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _requestInitialPermissionsAndInit();
            },
            child: const Text('Coba Lagi'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: TiketColors.dark.primary,
              foregroundColor: TiketColors.dark.onPrimary,
            ),
            onPressed: () async {
              Navigator.of(ctx).pop();
              await openAppSettings();
            },
            child: const Text('Buka Pengaturan'),
          ),
        ],
      ),
    );
  }

  /// Cold start optimization: get last known position immediately
  void _loadLocationInBackground() {
    if (kIsWeb || LocationService.hasTestLocationOverride) {
      _fetchLocation();
      return;
    }
    Geolocator.getLastKnownPosition()
        .then((last) {
          if (!mounted ||
              last == null ||
              LocationService.hasTestLocationOverride) {
            return;
          }
          final pos = LocationService.currentPos;
          setState(() {
            _location = LocationResult(
              lat: last.latitude,
              lng: last.longitude,
              accuracyMeter: last.accuracy,
              isGpsEnabled: true,
              isMockLocation: last.isMocked,
              posName: pos.posName,
              cabangName: pos.cabangName,
              fullAddress: pos.fullAddress,
              locationTag: pos.locationTag,
              tagColor: pos.tagColor,
            );
          });
        })
        .catchError((_) {});

    _fetchLocation();
  }

  void _showRatioPickerModal() {
    CameraRatioPickerModal.show(
      context,
      currentRatio: _aspectRatio,
      onRatioSelected: (ratio) => setState(() => _aspectRatio = ratio),
    );
  }

  void _showTimerPickerModal() {
    CameraTimerPickerModal.show(
      context,
      currentSeconds: _timerSeconds,
      onTimerSelected: (sec) {
        setState(() => _timerSeconds = sec);
        StorageService.saveCameraTimerSeconds(sec);
      },
    );
  }

  void _showRealtimeLocationPicker() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => LocationPickerModal(
        activePos: _activePos,
        onLocationSelected: (newPos) {
          LocationService.setCurrentPos(newPos);
          final updatedConfig = _watermarkConfig.copyWith(
            badgeTag: newPos.locationTag,
            badgeColor: newPos.tagColor,
          );
          setState(() {
            _activePos = newPos;
            _watermarkConfig = updatedConfig;
          });
          StorageService.saveWatermarkConfig(updatedConfig);
          _fetchLocation();
        },
      ),
    );
  }

  void _showTemplateQuickPicker() {
    TemplateQuickPickerModal.show(
      context,
      selectedTemplate: _selectedTemplate,
      onTemplateSelected: (t) => setState(() => _selectedTemplate = t),
      onLocationRefreshRequired: () {
        if (mounted) {
          setState(() {
            _activePos = LocationService.currentPos;
          });
        }
      },
    );
  }

  /// Fast bypass AI Cloud saat sinyal seluler lemah/dead-zone di pos parkir
  void _triggerFastBypass() {
    if (_aiBypassCompleter != null && !_aiBypassCompleter!.isCompleted) {
      _aiBypassCompleter!.complete(
        AiVerificationResult(
          status: VerificationStatus.perluCekManual,
          alasan:
              'Mode Sinyal Lemah: Teknisi memilih simpan cepat tanpa menunggu cloud AI.',
          poinGagal: [],
          poinLolos: [],
          confidenceScore: 0.5,
          providerName: 'Fast Signal Bypass',
          isFallback: true,
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('⚡ Sinyal Lemah: Foto dialihkan ke cek manual SPV.'),
            duration: const Duration(seconds: 2),
            backgroundColor: TiketColors.dark.dialog,
          ),
        );
      }
    }
  }

  /// Dialog blokir Fake GPS. Return true = lanjut darurat (hasil ditandai).
  Future<bool?> _confirmMockLocationProceed() {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: TiketColors.dark.danger),
            const SizedBox(width: 8),
            const Text(
              'Lokasi Tidak Valid (Fake GPS Terdeteksi)',
              style: TextStyle(fontSize: 15),
            ),
          ],
        ),
        content: const Text(
          'Mock Location aktif di HP ini. Matikan Fake GPS lalu jepret ulang.\n\nLanjut darurat hanya untuk kondisi khusus. Hasilnya OTOMATIS jadi cek manual dan ditandai untuk SPV.',
          style: TextStyle(fontSize: 12.5, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: TiketColors.dark.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Lanjut & Tandai'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleCapturePhoto() async {
    if (_isProcessingAI) return;
    _isProcessingAI = true;

    // Absensi: pastikan data standby & shift teknisi memiliki default jika belum terisi
    if (_selectedTemplate.jenis == TemplateCategory.absensi) {
      final setup = AbsensiSetupService.instance;
      final activeBranch = BranchService.instance.currentBranch;
      if (setup.lokasiStandby.trim().isEmpty) {
        setup.updateLokasi(activeBranch.defaultLocationTag);
      }
      if (setup.jadwalShift.trim().isEmpty ||
          BranchService.isShiftOfOtherBranch(setup.jadwalShift)) {
        setup.updateShift(AbsensiSetupService.autoDetectShift());
      }

      // SHUTTER INTERCEPT GUARD (DURASI KERJA MINIMAL & ISI DAILY DULU YA)
      final isPulangMode = setup.tipeLaporan == 'Pulang';
      if (isPulangMode) {
        final lastCheckIn = StorageService.getLastCheckInTime();
        if (lastCheckIn == null) {
          _isProcessingAI = false;
          _captureStep = 0;
          showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    color: TiketColors.dark.danger,
                    size: 24,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'Belum Ada Absen Masuk',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              content: const Text(
                'Belum ada catatan absen Masuk hari ini.\n\n'
                'Foto absen Masuk dulu sebelum absen Pulang.',
                style: TextStyle(fontSize: 13, height: 1.45),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text(
                    'Mengerti',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          );
          return;
        }

        final isEligible = AbsensiSetupService.isEligibleForAutoPulang(
          shift: setup.effectiveJadwalShift,
          checkInTime: lastCheckIn,
        );

        // 1. Cek Kelayakan Pulang (jam akhir shift sudah lewat)
        if (!isEligible) {
          _isProcessingAI = false;
          _captureStep = 0;
          final nowVerified = SecureTimeService.getVerifiedTime().accurateTime
              .toLocal();
          final refTime = lastCheckIn;
          final gate = AbsensiSetupService.pulangAllowedFrom(
            shift: setup.effectiveJadwalShift,
            checkInTime: refTime,
          );
          final worked = nowVerified.difference(refTime);
          showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              title: Row(
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    color: TiketColors.dark.danger,
                    size: 24,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'Belum Waktunya Pulang',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              content: Text(
                'Absen pulang belum bisa dilakukan karena shift belum selesai.\n\n'
                '• Shift: ${setup.effectiveJadwalShift}\n'
                '• Jam Sekarang (waktu terverifikasi): ${TimemarkFormatter.formatClockTime(nowVerified)}\n'
                '• Durasi Berjalan: ${worked.inHours}j ${worked.inMinutes.remainder(60)}m\n'
                '• Boleh Absen Pulang Mulai: Jam ${TimemarkFormatter.formatClockTime(gate)}\n\n'
                'Jam di foto memakai waktu terverifikasi ini, bukan jam HP.\n\n'
                'Salah pilih shift? Ganti shift di pengaturan Absensi, lalu coba lagi.',
                style: const TextStyle(fontSize: 13, height: 1.45),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text(
                    'Mengerti',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          );
          return;
        }

        // 2. Wajib Isi Daily Report Sebelum Jepret Foto Pulang
        if (!setup.isDailyHandoverComplete()) {
          _isProcessingAI = false;
          _captureStep = 0;
          final saved = await DailyPulangBottomSheet.show(context);
          if (saved == true && mounted) {
            _handleCapturePhoto();
          } else if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: const Text(
                  'Selesaikan Daily Task dulu, baru bisa absen pulang.',
                ),
                backgroundColor: TiketColors.dark.signal,
                duration: const Duration(seconds: 2),
              ),
            );
          }
          return;
        }
      } else {
        // MODE MASUK: PROTEKSI ABSENSI MASUK GANDA (DOUBLE CHECK-IN GUARD)
        final lastCheckIn = StorageService.getLastCheckInTime();
        if (lastCheckIn != null) {
          final isEligible = AbsensiSetupService.isEligibleForAutoPulang(
            shift: setup.effectiveJadwalShift,
            checkInTime: lastCheckIn,
          );
          if (isEligible) {
            // Jam shift sudah selesai -> otomatis alihkan ke mode Pulang
            setup.updateTipe('Pulang');
            if (mounted) setState(() {});
            if (!setup.isDailyHandoverComplete()) {
              _isProcessingAI = false;
              _captureStep = 0;
              final saved = await DailyPulangBottomSheet.show(context);
              if (saved == true && mounted) {
                _handleCapturePhoto();
              }
              return;
            }
          } else {
            // Masih dalam durasi shift aktif -> BLOKIR JEPET MASUK AGAR TIDAK DUPLIKAT!
            _isProcessingAI = false;
            _captureStep = 0;
            final worked = SecureTimeService.getVerifiedTime().accurateTime
                .toLocal()
                .difference(lastCheckIn);
            final remaining = AbsensiSetupService.getRemainingWorkTime(
              shift: setup.effectiveJadwalShift,
              checkInTime: lastCheckIn,
            );
            if (mounted) {
              showDialog(
                context: context,
                builder: (ctx) => AlertDialog(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  title: Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        color: TiketColors.dark.signal,
                        size: 24,
                      ),
                      const SizedBox(width: 8),
                      const Text(
                        'Sedang Shift Aktif',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  content: Text(
                    'Sudah absen masuk sebelumnya.\n\n'
                    '• Shift: ${setup.effectiveJadwalShift}\n'
                    '• Durasi Berjalan: ${worked.inHours}j ${worked.inMinutes.remainder(60)}m\n'
                    '• Sisa Waktu Shift: ${remaining != null ? "${remaining.inHours}j ${remaining.inMinutes.remainder(60)}m lagi" : "-"}\n\n'
                    'Tidak perlu foto absen masuk lagi. Tombol absen pulang otomatis aktif setelah jam shift selesai.',
                    style: const TextStyle(fontSize: 13, height: 1.45),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text(
                        'Mengerti',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              );
            }
            return;
          }
        }

        // Shift yang mulai > 2 jam lalu biasanya shift basi dari hari sebelumnya;
        // kalau dibiarkan, absen Masuk tercatat Terlambat.
        if (!StorageService.isDemoBypassActive()) {
          final now = SecureTimeService.getVerifiedTime().accurateTime
              .toLocal();
          final selectedShift = setup.effectiveJadwalShift;
          if (AbsensiSetupService.isLikelyWrongShift(selectedShift, now)) {
            final detected = AbsensiSetupService.autoDetectShift(now);
            final clock =
                '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
            final selectedName = selectedShift.split(' (').first.trim();
            final detectedName = detected.split(' (').first.trim();
            final choice = await showDialog<String>(
              context: context,
              builder: (ctx) => AlertDialog(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                title: Row(
                  children: [
                    Icon(
                      Icons.schedule_rounded,
                      color: TiketColors.dark.signal,
                      size: 24,
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'Shift Kamu Sudah Benar?',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Shift dipilih',
                      style: TextStyle(
                        fontSize: 12,
                        color: TiketColors.dark.mute,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      selectedShift,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Sekarang jam $clock, sudah lewat lebih dari 2 jam dari jam masuk shift ini. Kalau shift-nya benar, absen tetap tercatat Terlambat.',
                      style: const TextStyle(fontSize: 13, height: 1.45),
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('Batal'),
                  ),
                  if (detected != selectedShift &&
                      !AbsensiSetupService.isCustomShift(selectedShift))
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop('switch'),
                      child: Text('Ganti ke $detectedName'),
                    ),
                  FilledButton(
                    onPressed: () => Navigator.of(ctx).pop('keep'),
                    child: Text(
                      'Ya, pakai $selectedName',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            );
            if (!mounted) return;
            if (choice == null) {
              _isProcessingAI = false;
              _captureStep = 0;
              return;
            }
            if (choice == 'switch') {
              setup.updateShift(detected);
              setState(() {});
            }
          }
        }
      }
    }

    // Jika template yang dipilih adalah Maintenance (Pos/Barrier/Manless/Server),
    // teknisi langsung buka Setup Wizard Unit tanpa PIN.
    if (_selectedTemplate.isPerPoint) {
      _isProcessingAI = false;
      await showDialog(
        context: context,
        builder: (_) =>
            MaintenanceSetupDialog(initialTemplate: _selectedTemplate),
      );
      if (mounted) {
        // Reset _selectedTemplate kembali ke Absensi / Grooming agar saat balik
        // ke kamera grooming tombol shutter tidak memicu MaintenanceSetupDialog lagi
        final templates = TemplateRepository.instance.templates;
        final defaultAbsensi = templates.firstWhere(
          (t) => t.jenis == TemplateCategory.absensi,
          orElse: () => TemplateRepository.defaultTemplates.first,
        );
        setState(() {
          _selectedTemplate = defaultAbsensi;
          _activePos = LocationService.currentPos;
        });
      }
      return;
    }

    // Validasi Wajib GPS Aktif sebelum jepret foto
    final isGpsActive = await _checkGpsServiceAndPrompt(forceShow: true);
    if (!isGpsActive) {
      if (mounted) setState(() => _isProcessingAI = false);
      return;
    }

    // Real-Time GPS Guard: Pastikan koordinat real-time didapatkan sebelum watermark dibakar
    if (_location == null ||
        _location!.isDefaultFallback ||
        _location!.isFallback ||
        !_location!.isGpsEnabled) {
      final freshLoc = await LocationService.getCurrentLocation();
      if (mounted) {
        setState(() {
          _location = freshLoc;
        });
      }
    }

    // SEC-06: Absensi wajib memiliki GPS fix asli (bukan fallback POS) dan bukan mock location.
    if (_isAbsensiShutterBlocked) {
      if (mounted) {
        setState(() {
          _isProcessingAI = false;
          _captureStep = 0;
        });
      }
      return;
    }

    setState(() {
      _captureStep = 1;
    });
    await Future.delayed(const Duration(milliseconds: 50));

    final user =
        AuthRepository.instance.currentUser ?? AuthRepository.demoUsers[0];

    // Anti-Fraud: Gunakan Secure Verified Time untuk mencegah manipulasi jam HP manual
    final verifiedTime = SecureTimeService.getVerifiedTime();
    final capturedTimestamp = verifiedTime.accurateTime.toLocal();
    final hasRealFix = _location != null &&
        _location!.isGpsEnabled &&
        !_location!.isFallback &&
        !_location!.isDefaultFallback;
    final lat = hasRealFix ? _location!.lat : 0.0;
    final lng = hasRealFix ? _location!.lng : 0.0;
    final accuracy = hasRealFix ? _location!.accuracyMeter : 0.0;
    final currentAddress = _location?.fullAddress ?? _activePos.fullAddress;

    // Security Check: Fake GPS / Mock Location diblokir.
    final isMock = _location?.isMockLocation ?? false;
    bool mockOverride = false;
    if (isMock && mounted) {
      if (_isAbsensiMode) {
        setState(() {
          _isProcessingAI = false;
          _captureStep = 0;
        });
        return;
      }
      mockOverride = await _confirmMockLocationProceed() ?? false;
      if (!mockOverride) {
        if (mounted) setState(() => _isProcessingAI = false);
        return;
      }
    }

    final kodeVerifikasi = VerificationCodeGenerator.generateCode(
      timestamp: capturedTimestamp,
      lat: lat,
      lng: lng,
      userId: user.id,
    );

    String? capturedPath;
    Uint8List? capturedBytes;
    String? imageBase64;
    Future<String>? watermarkFuture;
    Future<Uint8List?>? watermarkBytesFuture;
    if (_cameraController != null && _cameraController!.value.isInitialized) {
      try {
        final isFrontCamera =
            _cameras.isNotEmpty &&
            _selectedCameraIndex < _cameras.length &&
            _cameras[_selectedCameraIndex].lensDirection ==
                CameraLensDirection.front;

        final xfile = await _cameraController!.takePicture();
        capturedPath = xfile.path;

        // Beri jeda 30ms ke UI loop agar animasi shutter camera merender mulus
        await Future.delayed(const Duration(milliseconds: 30));

        // Hitung aspek rasio target frame viewfinder (mendukung mode Full ratio, 3:4, 1:1, 9:16)
        final targetAspect = (_lastFrameW > 0 && _lastFrameH > 0)
            ? (_lastFrameW / _lastFrameH)
            : (_aspectRatio.value ?? (3 / 4));

        // Generate thumbnail cepat di background isolate dengan crop yang konsisten
        final rawBytes = await xfile.readAsBytes();
        capturedBytes = rawBytes;
        imageBase64 = await ImageWatermarkProcessor.generateAiVisionBase64(
          capturedPath,
          rawBytes,
          isFrontCamera,
          targetAspect,
        );
        imageBase64 ??= (rawBytes.isNotEmpty ? base64Encode(rawBytes) : null);

        // Apply permanent watermark to saved file in background with precise aspect ratio & HD quality
        if (mounted) setState(() => _captureStep = 2);
        await Future.delayed(const Duration(milliseconds: 30));

        if (kIsWeb) {
          // Web tidak punya file lokal yang bisa ditulis; render watermark ke byte
          // di memori supaya share/save Safari memakai foto yang sudah dibakar.
          watermarkBytesFuture = ImageWatermarkProcessor.applyWatermarkToBytes(
            imageBytes: rawBytes,
            timestamp: capturedTimestamp,
            lat: lat,
            lng: lng,
            fullAddress: currentAddress,
            kodeVerifikasi: kodeVerifikasi,
            config: _watermarkConfig,
            activeLocationTag: _activePos.locationTag,
            activeLocationColor: _activePos.tagColor,
            isAbsensi: _selectedTemplate.jenis == TemplateCategory.absensi,
            isFrontCamera: isFrontCamera,
            targetAspectRatio: targetAspect,
            jpegQuality: 93,
          );
        } else {
          watermarkFuture = ImageWatermarkProcessor.applyWatermarkToFile(
            imagePath: capturedPath,
            timestamp: capturedTimestamp,
            lat: lat,
            lng: lng,
            fullAddress: currentAddress,
            kodeVerifikasi: kodeVerifikasi,
            config: _watermarkConfig,
            activeLocationTag: _activePos.locationTag,
            activeLocationColor: _activePos.tagColor,
            isAbsensi: _selectedTemplate.jenis == TemplateCategory.absensi,
            isFrontCamera: isFrontCamera,
            targetAspectRatio: targetAspect,
            jpegQuality: 93,
          );
        }
      } catch (_) {}
    }

    // Perform Vision Scan against LLM
    if (mounted) setState(() => _captureStep = 3);
    await Future.delayed(const Duration(milliseconds: 30));
    final absensiSetup = AbsensiSetupService.instance;
    final isAbsensi = _selectedTemplate.jenis == TemplateCategory.absensi;
    _aiBypassCompleter = Completer<AiVerificationResult>();

    AiVerificationResult aiResult;
    // Pause preview di web selama request AI biar Safari iOS tidak membunuh tab
    // saat kamera aktif barengan dengan request jaringan.
    if (kIsWeb) {
      try {
        await _cameraController?.pausePreview();
      } catch (_) {}
    }
    try {
      final aiFuture = AiVisionService.verifyPhoto(
        template: _selectedTemplate,
        imageBase64: imageBase64,
        absensiKategori: isAbsensi ? absensiSetup.selectedKategori : null,
        hariKerja: isAbsensi ? absensiSetup.hariKerja : null,
        tipeLaporan: isAbsensi ? absensiSetup.tipeLaporan : null,
      );
      aiResult = await Future.any([aiFuture, _aiBypassCompleter!.future]);
    } catch (e) {
      aiResult = AiVerificationResult(
        status: VerificationStatus.perluCekManual,
        alasan:
            'Gagal terhubung ke AI Vision. Foto tersimpan aman untuk verifikasi manual.',
        poinGagal: [],
        poinLolos: [],
        confidenceScore: 0.5,
        providerName: 'Offline Fallback',
        isFallback: true,
      );
    } finally {
      if (kIsWeb) {
        try {
          await _cameraController?.resumePreview();
        } catch (_) {}
      }
    }

    // Override darurat mock: hasil dipaksa cek manual + ditandai jelas.
    if (mockOverride) {
      aiResult = AiVerificationResult(
        status: VerificationStatus.perluCekManual,
        alasan:
            '${aiResult.alasan} (GPS mock terdeteksi, perlu cek manual SPV).',
        poinGagal: aiResult.poinGagal,
        poinLolos: aiResult.poinLolos,
        confidenceScore: 0.4,
        providerName: aiResult.providerName,
        isFallback: true,
      );
    }

    if (!mounted) return;
    setState(() {
      _captureStep = 4;
      _isProcessingAI = false;
    });

    // Web: tunggu watermark byte sebelum modal dibuka supaya tombol share/save
    // memakai foto ber-watermark tanpa await (user activation Safari tetap valid).
    if (kIsWeb && watermarkBytesFuture != null) {
      try {
        final watermarkedBytes = await watermarkBytesFuture;
        if (watermarkedBytes != null && watermarkedBytes.isNotEmpty) {
          capturedBytes = watermarkedBytes;
          // Ganti blob URL kamera (foto mentah) dengan blob URL foto
          // ber-watermark, supaya riwayat/galeri/share tidak pernah
          // mengunduh foto tanpa watermark.
          capturedPath =
              createWebBlobUrl(watermarkedBytes, 'image/jpeg') ?? capturedPath;
        }
      } catch (e) {
        debugPrint('[Capture] Gagal render watermark web: $e');
      }
    }

    // Pre-burn watermark di background agar saat user konfirmasi / share, file sudah siap
    if (capturedPath != null && watermarkFuture != null) {
      unawaited(() async {
        try {
          final burned = await watermarkFuture;
          if (burned != null &&
              burned.isNotEmpty &&
              (kIsWeb || File(burned).existsSync())) {
            capturedPath = burned;
          }
        } catch (_) {}
      }());
    }

    // Build share text — teknisi has special Masuk/Pulang format (data dari SOP page)
    final absensiSetup2 = AbsensiSetupService.instance;
    final isTeknisi = _selectedTemplate.jenis == TemplateCategory.absensi;
    final lastTechName = StorageService.getLastTechnicianName().trim();
    final effectiveUserName = lastTechName.isNotEmpty
        ? lastTechName
        : user.nama;
    final currentTipeLaporan = absensiSetup2.tipeLaporan;
    final String shareText;
    if (isTeknisi) {
      if (currentTipeLaporan == 'Pulang') {
        final jamPulangText = absensiSetup2.effectiveJamPulang;
        // Salam pulang disesuaikan jam kepulangan (misal 18:00/22:00 -> Selamat Malam, 11:00 -> Selamat Siang)
        final greetingPulang = WhatsAppReportService.getGreetingFromTimeString(
          jamPulangText,
        );
        String rawSelesai = absensiSetup2.pekerjaanSelesai.trim();
        String rawBelum = absensiSetup2.pekerjaanBelum.trim();

        // Auto-sync fallback jika teks belum terisi dari bottom sheet: ambil dari DailyTaskService lokal
        if (rawSelesai.isEmpty || rawSelesai == '-') {
          final cached = DailyTaskService.getCachedTasksLocally();
          final completed = cached.where((t) => t.isCompleted).toList();
          final pending = cached.where((t) => !t.isCompleted).toList();
          if (completed.isNotEmpty) {
            final sb = StringBuffer();
            for (int i = 0; i < completed.length; i++) {
              final t = completed[i];
              final handoverStr = t.isHandover
                  ? ' (${DailyTaskService.handoverOriginLabel(t)})'
                  : '';
              final timeStr = (t.jamSelesai != null && t.jamSelesai!.isNotEmpty)
                  ? ' (Selesai ${t.jamSelesai})'
                  : '';
              sb.writeln('${i + 1}. ${t.judul}$handoverStr$timeStr');
            }
            rawSelesai = sb.toString().trim();
          }
          if (pending.isNotEmpty && (rawBelum.isEmpty || rawBelum == '-')) {
            final sb = StringBuffer();
            for (int i = 0; i < pending.length; i++) {
              final t = pending[i];
              final posMeta = t.isHandover
                  ? '${t.posName}, ${DailyTaskService.handoverOriginLabel(t)}'
                  : t.posName;
              sb.writeln(
                WhatsAppReportService.formatUnfinishedJob(
                  '${t.judul} ($posMeta)',
                  alasan: DailyTaskService.unfinishedReason(t),
                ),
              );
            }
            rawBelum = sb.toString().trim();
          }
        }

        final selesaiText = rawSelesai.isNotEmpty && rawSelesai != '-'
            ? WhatsAppReportService.formatAutoNumberedList(rawSelesai)
            : '-';
        // Alasan kenapa belum selesai ditulis di baris bawah dalam kurung:
        // "Pengecatan pulau" -> "Pengecatan pulau" + "(Cuaca hujan)"
        final belumText = rawBelum.isNotEmpty && rawBelum != '-'
            ? WhatsAppReportService.formatUnfinishedJobList(rawBelum)
            : '-';
        final nextShift = absensiSetup2.shiftSelanjutnya.trim().isNotEmpty
            ? absensiSetup2.shiftSelanjutnya.trim()
            : '-';
        shareText =
            '''$greetingPulang

Izin Update Laporan Jadwal Pulang Technical Support Staff

IT Support : $effectiveUserName
Lokasi Standby : ${absensiSetup2.lokasiStandby}
Jam Pulang : $jamPulangText
IT Support Shift Selanjutnya : $nextShift

List Pekerjaan yang Selesai :
$selesaiText

List Pekerjaan yang Belum Selesai :
$belumText

Terima Kasih''';
      } else {
        final greetingMasuk = WhatsAppReportService.getGreeting(
          capturedTimestamp,
        );
        // Gunakan jadwal shift yang sudah dipilih (efektif) atau deteksi jam foto
        final shiftText = absensiSetup2.jadwalShift.trim().isNotEmpty
            ? absensiSetup2.jadwalShift.trim()
            : AbsensiSetupService.autoDetectShift(capturedTimestamp);
        shareText =
            '''$greetingMasuk

Izin Update Laporan Jadwal Masuk Technical Support Staff

IT Support : $effectiveUserName
Lokasi Standby : ${absensiSetup2.lokasiStandby}
Jadwal Shift : $shiftText

Terima Kasih''';
      }
    } else {
      shareText =
          '''[PMAapp]
Kode: $kodeVerifikasi
Waktu: ${TimemarkFormatter.formatIndonesianFullDate(capturedTimestamp)} ${TimemarkFormatter.formatClockTime(capturedTimestamp)}
Lokasi: ${_activePos.posName} (${_activePos.cabangName})
Petugas: $effectiveUserName (${user.npp})
SOP: ${_selectedTemplate.nama} (${AbsensiSetupService.instance.selectedKategori.displayName})
Status: ${aiResult.isSesuai ? "LOLOS SOP (ACC)" : "TIDAK ACC"}
''';
    }

    // Catatan jujur jika koordinat dari fallback titik pos (GPS HP tidak aktif)
    final String fullShareText;
    if ((_location?.isFallback ?? false) || mockOverride) {
      final flags = [
        if (_location?.isFallback ?? false) 'titik pos (GPS HP tidak aktif)',
        if (mockOverride) 'GPS mock terdeteksi',
      ].join(', ');
      fullShareText = '$shareText\nCatatan GPS: $flags.';
    } else {
      fullShareText = shareText;
    }

    final webShareFileName =
        'Absensi_${capturedTimestamp.millisecondsSinceEpoch}.jpg';

    // Helper: Simpan data absensi & submission HANYA saat user konfirmasi (Simpan / Share WA / Share TG)
    bool alreadyCommitted = false;
    Future<void> commitRecord() async {
      if (alreadyCommitted) return;
      alreadyCommitted = true;

      // JAMINAN MUTLAK: Tunggu watermark selesai dibakar sebelum file disimpan ke record/galeri
      if (watermarkFuture != null) {
        try {
          final burned = await watermarkFuture.timeout(
            const Duration(seconds: 10),
          );
          if (burned.isNotEmpty && (kIsWeb || File(burned).existsSync())) {
            capturedPath = burned;
          }
        } catch (e) {
          debugPrint('[Capture] Error awaiting watermark in commitRecord: $e');
        }
      }

      // SEC-10: Foto tetap disimpan di direktori internal aplikasi (cache/app documents)
      // dengan pembersihan otomatis 7 hari oleh PhotoCleanupService (tidak disalin ke album publik galeri).

      final absSetup = AbsensiSetupService.instance;
      final isAbsensiSave = _selectedTemplate.jenis == TemplateCategory.absensi;
      final isTeknisiSave = isAbsensiSave;

      final submission = SubmissionModel(
        id: 'SUB-${DateTime.now().millisecondsSinceEpoch}',
        templateId: _selectedTemplate.id,
        templateName: _selectedTemplate.nama,
        userId: user.id,
        userName: effectiveUserName,
        userNpp: user.npp,
        posId: _activePos.posId,
        posName: _activePos.posName,
        cabangName: _activePos.cabangName,
        imagePath: capturedPath,
        imageBase64: imageBase64,
        timestampCapture: capturedTimestamp,
        lat: lat,
        lng: lng,
        akurasiMeter: accuracy,
        kodeVerifikasi: kodeVerifikasi,
        status: aiResult.status,
        alasanAI: aiResult.alasan,
        poinGagal: aiResult.poinGagal,
        poinLolos: aiResult.poinLolos,
        createdAt: DateTime.now(),
        absensiKategori: isAbsensiSave ? absSetup.selectedKategori : null,
        hariKerja: isTeknisiSave ? absSetup.hariKerja : null,
        lokasiStandby: isTeknisiSave ? absSetup.lokasiStandby : null,
        jadwalShift: isTeknisiSave ? absSetup.jadwalShift : null,
        tipeLaporan: isTeknisiSave ? currentTipeLaporan : null,
        jamPulang: isTeknisiSave && currentTipeLaporan == 'Pulang'
            ? absSetup.effectiveJamPulang
            : null,
        shiftSelanjutnya: isTeknisiSave && currentTipeLaporan == 'Pulang'
            ? absSetup.shiftSelanjutnya
            : null,
        pekerjaanSelesai: isTeknisiSave && currentTipeLaporan == 'Pulang'
            ? absSetup.pekerjaanSelesai
            : null,
        pekerjaanBelum: isTeknisiSave && currentTipeLaporan == 'Pulang'
            ? absSetup.pekerjaanBelum
            : null,
      );

      if (isAbsensiSave) {
        final attType = currentTipeLaporan == 'Pulang'
            ? AttendanceType.pulang
            : AttendanceType.masuk;
        String? duration;
        if (attType == AttendanceType.pulang) {
          DateTime? checkIn = StorageService.getLastCheckInTime();
          if (checkIn == null) {
            final shift = absSetup.effectiveJadwalShift;
            final match = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(shift);
            if (match != null) {
              final startH = int.tryParse(match.group(1) ?? '') ?? 10;
              final startM = int.tryParse(match.group(2) ?? '') ?? 0;
              final scheduledStart = DateTime(
                capturedTimestamp.year,
                capturedTimestamp.month,
                capturedTimestamp.day,
                startH,
                startM,
              );
              if (capturedTimestamp.isAfter(scheduledStart) &&
                  capturedTimestamp.difference(scheduledStart).inHours < 24) {
                checkIn = scheduledStart;
              }
            }
          }
          if (checkIn != null) {
            final diff = capturedTimestamp.difference(checkIn);
            final h = diff.inHours;
            final m = diff.inMinutes.remainder(60);
            duration = '${h}j ${m}m';
          }
        }

        final attRecord = AttendanceRecord(
          id: 'att_${capturedTimestamp.millisecondsSinceEpoch}',
          timestamp: capturedTimestamp,
          type: attType,
          shiftName: absSetup.effectiveJadwalShift,
          technicianName: StorageService.getLastTechnicianName().isNotEmpty
              ? StorageService.getLastTechnicianName()
              : effectiveUserName,
          posName: _activePos.posName,
          lat: lat,
          lng: lng,
          fullAddress: currentAddress,
          photoPath: capturedPath,
          workDuration: duration,
          isAiVerified: aiResult.isSesuai,
          aiStatusText: aiResult.statusDisplay,
        );
        // Web: photoPath cuma blob: URL yang mati setelah Safari reload.
        // Simpan byte foto ke IndexedDB agar riwayat tetap punya fotonya.
        if (kIsWeb && capturedBytes != null && capturedBytes.isNotEmpty) {
          await putPhotoBlob(attRecord.id, capturedBytes);
        }
        await StorageService.saveAttendanceRecord(attRecord);

        if (attType == AttendanceType.masuk) {
          if (aiResult.isSesuai) {
            await StorageService.saveLastCheckInTime(capturedTimestamp);

            unawaited(
              NotificationService.instance.showInstantAbsenMasukNotification(
                shift: absSetup.effectiveJadwalShift,
              ),
            );
            unawaited(
              NotificationService.instance.scheduleAbsenPulangNotification(
                shift: absSetup.effectiveJadwalShift,
                checkInTime: capturedTimestamp,
              ),
            );

            final isEligible = AbsensiSetupService.isEligibleForAutoPulang(
              shift: absSetup.effectiveJadwalShift,
              checkInTime: capturedTimestamp,
              currentTime: capturedTimestamp,
            );
            if (isEligible) {
              absSetup.updateTipe('Pulang');
            }
          }
        } else {
          await StorageService.clearLastCheckInTime();
          unawaited(
            NotificationService.instance.showInstantAbsenPulangNotification(
              shift: absSetup.effectiveJadwalShift,
              durationText: duration,
            ),
          );
          absSetup.updateTipe('Masuk');
        }
      }

      await SubmissionRepository.instance.addSubmission(submission);
      if (mounted) setState(() {});
    }

    // Verifikasi HIJAU absensi web: langsung coba salin caption (tanpa simpan ke galeri publik).
    if (kIsWeb && isTeknisi && aiResult.isSesuai && !aiResult.isFallback) {
      unawaited(() async {
        try {
          await Clipboard.setData(ClipboardData(text: fullShareText));
        } catch (_) {}
      }());
    }

    // Show Verification Result Modal (Tiket Design 11a/11b/11c)
    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (modalCtx) {
        return _TiketVerificationSheet(
          template: _selectedTemplate.jenis == TemplateCategory.absensi
              ? _selectedTemplate.copyWith(
                  nama:
                      AbsensiSetupService.instance.selectedKategori.displayName,
                )
              : _selectedTemplate,
          result: aiResult,
          kodeVerifikasi: kodeVerifikasi,
          imagePath: capturedPath,
          imageBytes: capturedBytes,
          // Analisa ulang foto yang sama saat koneksi AI gagal: teknisi tidak
          // perlu memotret ulang, cukup tekan tombol otak AI di modal.
          onRetryAi: mockOverride
              ? null
              : () async {
                  // Pakai foto yang sudah ada: base64 hasil kompresi AI, atau
                  // bytes/file asli kalau base64-nya tidak sempat dibentuk.
                  final bytesSnapshot = capturedBytes;
                  final pathSnapshot = capturedPath;
                  var payload = imageBase64;
                  if (payload == null || payload.isEmpty) {
                    if (bytesSnapshot != null && bytesSnapshot.isNotEmpty) {
                      payload = base64Encode(bytesSnapshot);
                    } else if (!kIsWeb && pathSnapshot != null) {
                      try {
                        payload = base64Encode(
                          await File(pathSnapshot).readAsBytes(),
                        );
                      } catch (_) {
                        payload = null;
                      }
                    }
                  }
                  if (payload == null || payload.isEmpty) {
                    return AiVerificationResult(
                      status: VerificationStatus.perluCekManual,
                      alasan:
                          'Foto tidak tersedia untuk dianalisa ulang. Simpan sebagai cek manual.',
                      poinGagal: const [],
                      poinLolos: const [],
                      confidenceScore: 0.0,
                      providerName: 'AI Retry',
                      isFallback: true,
                    );
                  }
                  if (kIsWeb) {
                    try {
                      await _cameraController?.pausePreview();
                    } catch (_) {}
                  }
                  try {
                    final retried = await AiVisionService.verifyPhoto(
                      template: _selectedTemplate,
                      imageBase64: payload,
                      absensiKategori: isAbsensi
                          ? absensiSetup.selectedKategori
                          : null,
                      hariKerja: isAbsensi ? absensiSetup.hariKerja : null,
                      tipeLaporan: isAbsensi ? absensiSetup.tipeLaporan : null,
                    );
                    // Simpan hasil terbaru supaya laporan yang dikirim ikut
                    // memakai status verifikasi yang baru.
                    aiResult = retried;
                    return retried;
                  } finally {
                    if (kIsWeb) {
                      try {
                        await _cameraController?.resumePreview();
                      } catch (_) {}
                    }
                  }
                },
          onRetake: () {
            Navigator.of(modalCtx).pop();
            if (mounted) {
              setState(() {
                _captureStep = 0;
                _isProcessingAI = false;
              });
            }
          },
          onCancel: () {
            Navigator.of(modalCtx).pop();
            if (mounted) {
              setState(() {
                _captureStep = 0;
                _isProcessingAI = false;
              });
            }
          },
          onShareWhatsApp: () async {
            if (kIsWeb) {
              // Panggil share SEBELUM await apa pun: Safari iOS membatalkan
              // navigator.share jika user activation sudah habis.
              final shareFuture = ShareHelper.shareToWhatsApp(
                text: fullShareText,
                imagePath: capturedPath ?? '',
                imageBytes: capturedBytes,
                fileName: webShareFileName,
              );
              await commitRecord();
              await shareFuture;
              return;
            }
            await commitRecord();
            await ShareHelper.shareToWhatsApp(
              text: fullShareText,
              imagePath: capturedPath ?? '',
            );
          },
          onShareTelegram: () async {
            if (kIsWeb) {
              final shareFuture = ShareHelper.shareToTelegram(
                text: fullShareText,
                imagePath: capturedPath ?? '',
                imageBytes: capturedBytes,
                fileName: webShareFileName,
              );
              await commitRecord();
              await shareFuture;
              return;
            }
            await commitRecord();
            await ShareHelper.shareToTelegram(
              text: fullShareText,
              imagePath: capturedPath ?? '',
            );
          },
          onSave: () async {
            if (kIsWeb) {
              // iOS Safari: buka share sheet agar user bisa pilih
              // "Simpan Gambar" dan foto benar-benar masuk Galeri.
              final saveFuture = ShareHelper.savePhotoToGalleryOutcome(
                capturedPath,
                imageBytes: capturedBytes,
                fileName: webShareFileName,
                shareSheetOnWeb: true,
              );
              // Caption disalin juga di sini: tap tombol = gesture user, jadi
              // Safari masih mengizinkan clipboard walau auto-copy tadi ditolak.
              unawaited(() async {
                try {
                  await Clipboard.setData(ClipboardData(text: fullShareText));
                } catch (_) {}
              }());
              await commitRecord();
              final outcome = await saveFuture;
              if (modalCtx.mounted) Navigator.of(modalCtx).pop();
              if (mounted) {
                setState(() {
                  _captureStep = 0;
                  _isProcessingAI = false;
                });
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Laporan tersimpan. ${outcome.saveHint}'),
                    backgroundColor: outcome == WebShareOutcome.failed
                        ? TiketColors.dark.danger
                        : outcome == WebShareOutcome.cancelled
                        ? TiketColors.dark.signal
                        : TiketColors.dark.ok,
                    behavior: SnackBarBehavior.floating,
                    duration: const Duration(seconds: 4),
                  ),
                );
              }
              return;
            }
            await commitRecord();
            if (modalCtx.mounted) Navigator.of(modalCtx).pop();
            if (mounted) {
              setState(() {
                _captureStep = 0;
                _isProcessingAI = false;
              });
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Row(
                    children: [
                      const Icon(
                        Icons.check_circle,
                        color: Colors.white,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Foto timemark tersimpan (${aiResult.statusDisplay})',
                      ),
                    ],
                  ),
                  backgroundColor: TiketColors.dark.ok,
                  behavior: SnackBarBehavior.floating,
                ),
              );
            }
          },
        );
      },
    );
    if (mounted) {
      setState(() {
        _captureStep = 0;
        _isProcessingAI = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final lastSubmission = SubmissionRepository.instance.submissions.isNotEmpty
        ? SubmissionRepository.instance.submissions.first
        : null;

    final currentAddress = _location?.fullAddress ?? _activePos.fullAddress;
    final isDark = ThemeService.isDarkMode(context);
    // Chrome is ALWAYS black in both themes per DESIGN.md:65
    const scaffoldBg = Colors.black;

    return Scaffold(
      key: _scaffoldKey,
      drawer: CameraDrawer(onRefreshDailyTasksBadge: _refreshDailyTasksBadge),
      backgroundColor: scaffoldBg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final totalW = constraints.maxWidth;
            final totalH = constraints.maxHeight;

            // Reserve fixed slot for top bar (~64) and bottom bar (~150).
            const topBarH = 64.0;
            const bottomBarH = 150.0;
            final midH = totalH - topBarH - bottomBarH;

            final isFull = _aspectRatio == CameraAspectRatio.ratioFull;

            // Target frame size for the chosen aspect ratio.
            double frameW, frameH;
            if (isFull) {
              frameW = totalW;
              frameH = midH;
            } else {
              frameW = totalW;
              final r = _aspectRatio.value ?? (3 / 4);
              final desiredH = frameW / r;
              if (desiredH > midH) {
                frameH = midH;
                frameW = midH * r;
              } else {
                frameH = desiredH;
              }
            }

            // Simpan dimensi frame viewfinder untuk kalkulasi crop aspect ratio foto
            _lastFrameW = frameW;
            _lastFrameH = frameH;

            return Stack(
              children: [
                // 1. Black background fill per DESIGN.md:65
                Container(color: Colors.black),

                // 2. Viewfinder (vertically centered between top & bottom bars)
                Positioned(
                  left: (totalW - frameW) / 2,
                  top: topBarH + (midH - frameH) / 2,
                  width: frameW,
                  height: frameH,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (details) {
                      _handleTapToFocus(details.localPosition, frameW, frameH);
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Camera Preview (Web menggunakan buildPreview langsung agar sesuai rasio 3:4 tanpa terzoom)
                        if (_isCameraInitialized && _cameraController != null)
                          ClipRect(
                            child: kIsWeb
                                ? SizedBox.expand(
                                    child: _cameraController!.buildPreview(),
                                  )
                                : FittedBox(
                                    fit: BoxFit.cover,
                                    child: SizedBox(
                                      width:
                                          _cameraController!
                                              .value
                                              .previewSize
                                              ?.height ??
                                          frameW,
                                      height:
                                          _cameraController!
                                              .value
                                              .previewSize
                                              ?.width ??
                                          frameH,
                                      child: CameraPreview(_cameraController!),
                                    ),
                                  ),
                          )
                        else
                          Container(
                            color: Colors.black,
                            child: const Center(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  SizedBox(
                                    width: 32,
                                    height: 32,
                                    child: CircularProgressIndicator(
                                      color: Colors.white,
                                      strokeWidth: 3,
                                    ),
                                  ),
                                  SizedBox(height: 14),
                                  Text(
                                    'Loading',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 0.2,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                        // Tactical Optical Crop & Corner Brackets Frame Guide
                        const IgnorePointer(
                          child: SizedBox.expand(
                            child: CustomPaint(
                              painter: TacticalOpticalFramePainter(),
                            ),
                          ),
                        ),

                        // Animated Focus Reticle Ring (Tap-to-focus visual feedback)
                        if (_showFocusRing && _focusPoint != null)
                          Positioned(
                            left: (_focusPoint!.dx - 28).clamp(
                              0.0,
                              (frameW - 56).clamp(0.0, frameW),
                            ),
                            top: (_focusPoint!.dy - 28).clamp(
                              0.0,
                              (frameH - 56).clamp(0.0, frameH),
                            ),
                            child: IgnorePointer(
                              child: TweenAnimationBuilder<double>(
                                key: ValueKey(_focusPoint),
                                tween: Tween(begin: 1.35, end: 1.0),
                                duration: const Duration(milliseconds: 220),
                                curve: Curves.easeOutBack,
                                builder: (context, scale, child) {
                                  return Transform.scale(
                                    scale: scale,
                                    child: Container(
                                      width: 56,
                                      height: 56,
                                      decoration: BoxDecoration(
                                        border: Border.all(
                                          color: TiketColors.dark.signal,
                                          width: 1.8,
                                        ),
                                        borderRadius: BorderRadius.circular(8),
                                        boxShadow: [
                                          BoxShadow(
                                            color: TiketColors.dark.signal
                                                .withValues(alpha: 0.35),
                                            blurRadius: 8,
                                            spreadRadius: 1,
                                          ),
                                        ],
                                      ),
                                      child: Center(
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            color: TiketColors.dark.signal,
                                            shape: BoxShape.circle,
                                          ),
                                          child: const SizedBox(width: 5, height: 5),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),

                        // Interactive Live Watermark bounded within viewfinder (hanya tampil jika kamera sudah siap)
                        if (_isCameraInitialized && _cameraController != null)
                          Positioned.fill(
                            child: InteractiveWatermark(
                              lat: (_location != null &&
                                      _location!.isGpsEnabled &&
                                      !_location!.isFallback &&
                                      !_location!.isDefaultFallback)
                                  ? _location!.lat
                                  : 0.0,
                              lng: (_location != null &&
                                      _location!.isGpsEnabled &&
                                      !_location!.isFallback &&
                                      !_location!.isDefaultFallback)
                                  ? _location!.lng
                                  : 0.0,
                              fullAddress: currentAddress,
                              kodeVerifikasi: 'VERIFYING...',
                              template: _selectedTemplate,
                              config: _watermarkConfig,
                              activeLocationTag: _activePos.locationTag,
                              activeLocationColor: _activePos.tagColor,
                              onConfigChanged: (newConfig) {
                                setState(() => _watermarkConfig = newConfig);
                                StorageService.saveWatermarkConfig(newConfig);
                              },
                            ),
                          ),

                        // Floating Shortcut Location Button (Bottom-Right of Viewfinder: 64x32 visual inside 64x48 hit box)
                        if (_isCameraInitialized && _cameraController != null)
                          Positioned(
                            right: 8,
                            bottom: 8,
                            child: Semantics(
                              label: 'Pilih lokasi realtime',
                              button: true,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: _showRealtimeLocationPicker,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minWidth: 64,
                                    minHeight: 48,
                                  ),
                                  child: Center(
                                    child: Container(
                                      width: 64,
                                      height: 32,
                                      decoration: BoxDecoration(
                                        color: TiketColors.dark.bandRaise,
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                          color: TiketColors.dark.bandLine,
                                          width: 1.5,
                                        ),
                                      ),
                                      child: const Center(
                                        child: Icon(
                                          Icons.location_on_rounded,
                                          color: Colors.white,
                                          size: 16,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),

                // 3. Top Floating Overlay Bar (Labelled 'Menu' band pill with pending badge)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: topBarH,
                  child: Container(
                    color: isFull ? Colors.transparent : Colors.black,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        ValueListenableBuilder<int>(
                          valueListenable:
                              DailyTaskService.pendingCountNotifier,
                          builder: (context, pendingCount, _) {
                            return Theme(
                              data: Theme.of(context).copyWith(
                                extensions: const [TiketColors.dark],
                              ),
                              child: TiketPill(
                                label: 'Menu',
                                icon: Icons.menu_rounded,
                                kind: TiketPillKind.band,
                                badge: pendingCount > 0
                                    ? (pendingCount > 99
                                        ? '99+'
                                        : '$pendingCount')
                                    : null,
                                onPressed: () =>
                                    _scaffoldKey.currentState?.openDrawer(),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),

                // 4. Top-right Control Column (Timer, Flash, Flip, Ratio)
                Positioned(
                  top: 10,
                  right: 14,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // 1. Timer Button (44 visual, 48 hit)
                      Semantics(
                        label: _timerSeconds > 0
                            ? 'Timer foto ${_timerSeconds}s'
                            : 'Pengaturan timer foto',
                        button: true,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          child: Center(
                            child: Material(
                              color: _timerSeconds > 0
                                  ? TiketColors.dark.signal
                                      .withValues(alpha: 0.22)
                                  : TiketColors.dark.bandRaise,
                              shape: CircleBorder(
                                side: BorderSide(
                                  color: _timerSeconds > 0
                                      ? TiketColors.dark.signal
                                      : TiketColors.dark.bandLine,
                                  width: 1.5,
                                ),
                              ),
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: _isCountingDown
                                    ? null
                                    : _showTimerPickerModal,
                                child: SizedBox(
                                  width: 44,
                                  height: 44,
                                  child: Center(
                                    child: _timerSeconds > 0
                                        ? Text(
                                            '${_timerSeconds}s',
                                            style: TextStyle(
                                              color: TiketColors.dark.signal,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w800,
                                              fontFamily: 'Figtree',
                                            ),
                                          )
                                        : const Icon(
                                            Icons.timer_outlined,
                                            color: Colors.white,
                                            size: 20,
                                          ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),

                      // 2. Flash Toggle Button (44 visual, 48 hit)
                      Semantics(
                        label: 'Pengaturan lampu kilat kamera',
                        button: true,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          child: Center(
                            child: Material(
                              color: TiketColors.dark.bandRaise,
                              shape: CircleBorder(
                                side: BorderSide(
                                  color: TiketColors.dark.bandLine,
                                  width: 1.5,
                                ),
                              ),
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: _toggleFlash,
                                child: SizedBox(
                                  width: 44,
                                  height: 44,
                                  child: Center(
                                    child: Icon(
                                      _flashMode == FlashMode.off
                                          ? Icons.flash_off_rounded
                                          : (_flashMode == FlashMode.auto
                                              ? Icons.flash_auto_rounded
                                              : (_flashMode == FlashMode.torch
                                                  ? Icons.flashlight_on_rounded
                                                  : Icons.flash_on_rounded)),
                                      color: _flashMode == FlashMode.off
                                          ? Colors.white
                                          : (_flashMode == FlashMode.torch
                                              ? Colors.cyanAccent
                                              : Colors.amber),
                                      size: 20,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),

                      // 3. Camera Flip Switch (44 visual, 48 hit)
                      Semantics(
                        label: 'Putar kamera depan atau belakang',
                        button: true,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          child: Center(
                            child: Material(
                              color: TiketColors.dark.bandRaise,
                              shape: CircleBorder(
                                side: BorderSide(
                                  color: TiketColors.dark.bandLine,
                                  width: 1.5,
                                ),
                              ),
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: _toggleCameraFlip,
                                child: const SizedBox(
                                  width: 44,
                                  height: 44,
                                  child: Center(
                                    child: Icon(
                                      Icons.flip_camera_ios_rounded,
                                      color: Colors.white,
                                      size: 20,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),

                      // 4. Aspect Ratio Button (44 visual, 48 hit)
                      Semantics(
                        label: 'Pilih rasio foto',
                        tooltip: 'Pilih rasio foto',
                        button: true,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          child: Center(
                            child: Material(
                              color: TiketColors.dark.bandRaise,
                              shape: CircleBorder(
                                side: BorderSide(
                                  color: TiketColors.dark.bandLine,
                                  width: 1.5,
                                ),
                              ),
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: _showRatioPickerModal,
                                child: SizedBox(
                                  width: 44,
                                  height: 44,
                                  child: Center(
                                    child: Text(
                                      _aspectRatio.label,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        fontFamily: 'Figtree',
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // 5. Bottom Controls Bar (fixed at bottom, chrome always black)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: bottomBarH,
                  child: Container(
                    decoration: BoxDecoration(
                      color: isFull ? Colors.transparent : Colors.black,
                      gradient: isFull
                          ? LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.transparent,
                                Colors.black.withValues(alpha: 0.55),
                                Colors.black.withValues(alpha: 0.85),
                              ],
                            )
                          : null,
                    ),
                    child: Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: isFull ? 12 : 8,
                        ),
                        child: _buildControlsRow(
                          lastSubmission: lastSubmission,
                          isTransparent: isFull,
                          isDark: isDark,
                        ),
                      ),
                    ),
                  ),
                ),

                // 6. Processing AI Loading Overlay — Dynamic Floating Pill (Non-intrusive di atas kontrol bawah)
                if (_absensiShutterBlockMessage != null && !_isProcessingAI)
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: bottomBarH + 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: TiketColors.dark.dangerTint,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: TiketColors.dark.danger,
                          width: 1.2,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.location_off_rounded,
                            color: TiketColors.dark.danger,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _absensiShutterBlockMessage!,
                              style: TextStyle(
                                color: TiketColors.dark.ink,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                fontFamily: 'Figtree',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          TextButton(
                            style: TextButton.styleFrom(
                              backgroundColor: TiketColors.dark.primary,
                              foregroundColor: TiketColors.dark.onPrimary,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              minimumSize: const Size(44, 34),
                            ),
                            onPressed: () {
                              LocationService.clearLocationCache();
                              _fetchLocation();
                            },
                            child: const Text(
                              'Coba Lagi',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (_isProcessingAI)
                  Positioned.fill(
                    child: _TiketProcessingOverlay(
                      currentStep: _captureStep,
                      templateName:
                          _selectedTemplate.jenis == TemplateCategory.absensi
                              ? AbsensiSetupService
                                  .instance
                                  .selectedKategori
                                  .displayName
                              : _selectedTemplate.nama,
                      categoryName:
                          _selectedTemplate.jenis == TemplateCategory.absensi
                              ? 'Absensi'
                              : _selectedTemplate.jenis.displayName,
                      onFastBypass: _triggerFastBypass,
                    ),
                  ),
                // Countdown overlay
                if (_isCountingDown)
                  Positioned.fill(
                    child: Container(
                      color: Colors.black.withValues(alpha: 0.45),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 120,
                              height: 120,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.black.withValues(alpha: 0.7),
                                border: Border.all(
                                  color: Colors.white,
                                  width: 3,
                                ),
                              ),
                              child: Center(
                                child: Text(
                                  '$_countdownValue',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 56,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Foto dalam $_countdownValue detik',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 12),
                            GestureDetector(
                              onTap: _cancelTimer,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.close,
                                      color: Colors.black,
                                      size: 16,
                                    ),
                                    SizedBox(width: 4),
                                    Text(
                                      'Batal',
                                      style: TextStyle(
                                        color: Colors.black,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildAttendanceShiftShortcutPill(
    bool isTransparent, {
    bool isDark = true,
  }) {
    final absSetup = AbsensiSetupService.instance;
    final isCheckedInActive = StorageService.hasCheckedInTodayWithoutCheckOut();
    final lastCheckIn = StorageService.getLastCheckInTime();
    // honey: pakai waktu terverifikasi supaya pill tidak membuka mode Pulang lebih awal dari gate absen
    final now = SecureTimeService.getVerifiedTime().accurateTime.toLocal();
    final shift = absSetup.effectiveJadwalShift;
    final shiftShort = shift.split('(').first.trim();

    String label;
    Color accentColor;

    if (isCheckedInActive &&
        lastCheckIn != null &&
        now.isAfter(lastCheckIn)) {
      final diff = now.difference(lastCheckIn);
      final hours = diff.inHours;
      final minutes = diff.inMinutes.remainder(60);

      // Cek apakah waktu kerja minimal sudah terpenuhi (8 jam / 4 jam Shift 2.2)
      final isEligible = AbsensiSetupService.isEligibleForAutoPulang(
        shift: shift,
        checkInTime: lastCheckIn,
        currentTime: now,
      );

      if (isEligible) {
        if (absSetup.tipeLaporan != 'Pulang') {
          absSetup.updateTipe('Pulang');
        }
        final hasDaily = absSetup.isDailyHandoverComplete();
        label = hasDaily
            ? 'Pulang (Kerja: $shiftShort)'
            : 'Pulang (Kerja: $shiftShort) • Isi daily dulu ya!';
        accentColor = hasDaily
            ? TiketColors.dark.okText
            : TiketColors.dark.signal;
      } else {
        if (absSetup.tipeLaporan != 'Masuk') {
          absSetup.updateTipe('Masuk');
        }
        label = 'Kerja : $shiftShort (${hours}j ${minutes}m)';
        accentColor = TiketColors.dark.signal;
      }
    } else {
      // Tidak sedang berdinas / sudah absen pulang
      if (absSetup.tipeLaporan != 'Masuk') {
        absSetup.updateTipe('Masuk');
      }
      label = 'Masuk : $shiftShort';
      accentColor = TiketColors.dark.okText;
    }

    final isModePulangTap =
        absSetup.tipeLaporan == 'Pulang' &&
        isCheckedInActive &&
        lastCheckIn != null &&
        AbsensiSetupService.isEligibleForAutoPulang(
          shift: shift,
          checkInTime: lastCheckIn,
          currentTime: now,
        );

    return GestureDetector(
      key: const Key('attendance_shift_shortcut_pill'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (isModePulangTap) {
          DailyPulangBottomSheet.show(context).then((saved) {
            if (mounted && saved == true) {
              setState(() {});
            }
          });
        } else {
          AbsensiKategoriDialog.show(
            context,
            onSaved: () {
              if (mounted) setState(() {});
            },
          );
        }
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        child: Center(
          widthFactor: 1,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: TiketColors.dark.bandRaise,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: TiketColors.dark.bandLine,
                width: 1.5,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accentColor,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Figtree',
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.arrow_drop_down_rounded,
                  color: Colors.white70,
                  size: 18,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildControlsRow({
    required SubmissionModel? lastSubmission,
    required bool isTransparent,
    required bool isDark,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        // Left: Last Photo Thumbnail / Galeri Foto
        Semantics(
          label: 'Buka galeri riwayat foto',
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              HapticFeedback.lightImpact();
              Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const GalleryScreen()));
            },
            child: Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: TiketColors.dark.bandRaise,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: TiketColors.dark.bandLine,
                        width: 1.5,
                      ),
                    ),
                    child:
                        (lastSubmission != null &&
                            lastSubmission.imagePath != null &&
                            lastSubmission.imagePath!.isNotEmpty)
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: AppFileImage(
                              path: lastSubmission.imagePath!,
                              cacheWidth: 800,
                              fit: BoxFit.cover,
                              errorBuilder: (ctx, err, stack) => const Icon(
                                Icons.photo_library_outlined,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                          )
                        : const Icon(
                            Icons.photo_library_outlined,
                            color: Colors.white,
                            size: 22,
                          ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'Galeri',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      fontFamily: 'Figtree',
                      color: TiketColors.dark.body,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        // Center: Floating Attendance Shift Shortcut Pill + Shutter Button
        Flexible(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildAttendanceShiftShortcutPill(isTransparent, isDark: isDark),
                const SizedBox(height: 8),
                Semantics(
                  label: _isCountingDown
                      ? 'Batalkan timer foto'
                      : 'Ambil foto verifikasi',
                  button: true,
                  enabled: !_isProcessingAI && !_isAbsensiShutterBlocked,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: (_isProcessingAI || _isAbsensiShutterBlocked)
                        ? null
                        : () {
                            HapticFeedback.mediumImpact();
                            if (_isCountingDown) {
                              _cancelTimer();
                            } else {
                              _startTimedCapture();
                            }
                          },
                    child: Container(
                      width: 78,
                      height: 78,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.transparent,
                        border: Border.all(
                          color: (_isProcessingAI || _isAbsensiShutterBlocked)
                              ? Colors.white24
                              : TiketColors.dark.signal,
                          width: 3.5,
                        ),
                      ),
                      padding: const EdgeInsets.all(4.5),
                      child: Container(
                        decoration: BoxDecoration(
                          color: (_isProcessingAI || _isAbsensiShutterBlocked)
                              ? Colors.grey.shade700
                              : Colors.white,
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: _isProcessingAI
                              ? const SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      Colors.black,
                                    ),
                                  ),
                                )
                              : const Icon(
                                  Icons.camera_alt_rounded,
                                  color: Colors.black,
                                  size: 28,
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        // Right: Template Icon "SOP" Shortcut Button
        Semantics(
          label: 'Pilih template SOP',
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              HapticFeedback.lightImpact();
              _showTemplateQuickPicker();
            },
            child: Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: TiketColors.dark.bandRaise,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: TiketColors.dark.bandLine,
                        width: 1.5,
                      ),
                    ),
                    child: const Icon(
                      Icons.assignment_outlined,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'SOP',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      fontFamily: 'Figtree',
                      color: TiketColors.dark.body,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// State 10a/10b: In-screen AI Processing Dialog Card (Tiket Redesign)
class _TiketProcessingOverlay extends StatelessWidget {
  final int currentStep;
  final String templateName;
  final String categoryName;
  final VoidCallback? onFastBypass;

  const _TiketProcessingOverlay({
    required this.currentStep,
    required this.templateName,
    required this.categoryName,
    this.onFastBypass,
  });

  @override
  Widget build(BuildContext context) {
    final colors = TiketColors.dark;

    return Container(
      color: Colors.black.withValues(alpha: 0.72),
      child: Center(
        child: Container(
          width: double.infinity,
          margin: const EdgeInsets.symmetric(horizontal: 24),
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: colors.dialog,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: colors.bandLine, width: 1.0),
            boxShadow: const [
              BoxShadow(
                color: Colors.black54,
                blurRadius: 20,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                categoryName,
                style: TextStyle(
                  fontFamily: 'Figtree',
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colors.body,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Analisa AI',
                style: TextStyle(
                  fontFamily: 'Figtree',
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 18),

              // Step 1: Foto disiapkan
              _buildStepItem(
                label: 'Foto disiapkan',
                isDone: currentStep >= 2,
                isActive: currentStep == 1,
                colors: colors,
              ),
              const SizedBox(height: 14),

              // Step 2: Mengirim foto ke server AI
              _buildStepItem(
                label: 'Mengirim foto ke server AI',
                isDone: currentStep >= 3,
                isActive: currentStep == 2,
                colors: colors,
              ),
              const SizedBox(height: 14),

              // Step 3: AI memeriksa kesesuaian dengan SOP
              _buildStepItem(
                label: 'AI memeriksa kesesuaian dengan SOP',
                isDone: currentStep >= 4,
                isActive: currentStep == 3,
                colors: colors,
              ),

              const SizedBox(height: 18),
              Divider(color: colors.hairline, height: 1),
              const SizedBox(height: 16),

              const Text(
                'Foto sedang diperiksa AI. Jangan tutup halaman ini.',
                style: TextStyle(
                  fontFamily: 'Figtree',
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Biasanya selesai dalam 5-15 detik.',
                style: TextStyle(
                  fontFamily: 'Figtree',
                  fontSize: 12,
                  color: colors.body,
                ),
              ),

              if (currentStep >= 2 && onFastBypass != null) ...[
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: TiketPill(
                    label: 'Sinyal Lemah? Lewati & Simpan Cepat',
                    kind: TiketPillKind.secondary,
                    expand: true,
                    onPressed: onFastBypass,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStepItem({
    required String label,
    required bool isDone,
    required bool isActive,
    required TiketColors colors,
  }) {
    Widget leading;
    if (isDone) {
      leading = const StatusMarker(status: TiketStatus.ok, size: 18);
    } else if (isActive) {
      leading = const SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(
          strokeWidth: 2.2,
          valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
        ),
      );
    } else {
      leading = const StatusMarker(status: TiketStatus.notStarted, size: 18);
    }

    return Row(
      children: [
        leading,
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Figtree',
              fontSize: 14,
              fontWeight: isDone || isActive ? FontWeight.w600 : FontWeight.w500,
              color: isDone || isActive ? Colors.white : colors.mute,
            ),
          ),
        ),
      ],
    );
  }
}

/// State 11a/11b/11c: Attendance AI Verification Result Sheet (Tiket Redesign)
class _TiketVerificationSheet extends StatefulWidget {
  final TemplateModel template;
  final AiVerificationResult result;
  final String kodeVerifikasi;
  final String? imagePath;
  final Uint8List? imageBytes;
  final Future<AiVerificationResult> Function()? onRetryAi;
  final VoidCallback onRetake;
  final VoidCallback onCancel;
  final VoidCallback onSave;
  final VoidCallback? onShareWhatsApp;
  final VoidCallback? onShareTelegram;

  const _TiketVerificationSheet({
    required this.template,
    required this.result,
    required this.kodeVerifikasi,
    this.imagePath,
    this.imageBytes,
    this.onRetryAi,
    required this.onRetake,
    required this.onCancel,
    required this.onSave,
    this.onShareWhatsApp,
    this.onShareTelegram,
  });

  @override
  State<_TiketVerificationSheet> createState() =>
      _TiketVerificationSheetState();
}

class _TiketVerificationSheetState extends State<_TiketVerificationSheet> {
  late AiVerificationResult _result = widget.result;
  bool _isRetrying = false;

  Future<void> _handleRetry() async {
    if (widget.onRetryAi == null || _isRetrying) return;
    setState(() => _isRetrying = true);
    AiVerificationResult? updated;
    try {
      updated = await widget.onRetryAi!();
    } catch (_) {
      updated = null;
    }
    if (!mounted) return;
    setState(() {
      if (updated != null) _result = updated;
      _isRetrying = false;
    });
  }

  void _showZoomPreview() {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: Stack(
          alignment: Alignment.center,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: widget.imageBytes != null
                  ? Image.memory(
                      widget.imageBytes!,
                      fit: BoxFit.contain,
                    )
                  : (widget.imagePath != null
                      ? AppFileImage(
                          path: widget.imagePath!,
                          fit: BoxFit.contain,
                        )
                      : const SizedBox.shrink()),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = TiketColors.dark;

    final isLolos = _result.isSesuai && !_result.isFallback;
    final isFallback = _result.isFallback ||
        _result.status == VerificationStatus.perluCekManual;
    final isBelumLolos = !_result.isSesuai && !_result.isFallback;

    final screenH = MediaQuery.of(context).size.height;
    final maxSheetH = screenH > 0 ? screenH * 0.90 : 680.0;

    return Theme(
      data: Theme.of(context).copyWith(
        extensions: const [TiketColors.dark],
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxSheetH),
          child: Container(
            decoration: BoxDecoration(
              color: colors.dialog,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(
                top: BorderSide(color: colors.bandLine, width: 1.0),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.hairline,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.template.nama,
                          style: const TextStyle(
                            fontFamily: 'Figtree',
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 22),
                        onPressed: widget.onCancel,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                      ),
                    ],
                  ),
                ),
                Divider(color: colors.hairline, height: 16),

                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Status Card (11a / 11b / 11c)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: colors.soft,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isLolos
                                  ? colors.ok
                                  : colors.signal,
                              width: 1.2,
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              StatusMarker(
                                status: isLolos
                                    ? TiketStatus.ok
                                    : TiketStatus.attention,
                                size: 22,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      isLolos
                                          ? 'Foto lolos validasi'
                                          : (isFallback
                                              ? 'Verifikasi AI terputus'
                                              : 'Foto belum lolos validasi'),
                                      style: const TextStyle(
                                        fontFamily: 'Figtree',
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      isLolos
                                          ? 'Verifikasi selesai, foto siap dikirim ke laporan · keyakinan AI ${(_result.confidenceScore * 100).toInt()}%'
                                          : (isFallback
                                              ? 'Foto dialihkan untuk cek manual oleh Supervisor'
                                              : '${_result.poinGagal.isNotEmpty ? _result.poinGagal.length : 1} hal perlu diperbaiki · keyakinan AI ${(_result.confidenceScore * 100).toInt()}%'),
                                      style: TextStyle(
                                        fontFamily: 'Figtree',
                                        fontSize: 12,
                                        color: colors.body,
                                        height: 1.35,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Foto saat ini + Kode Verifikasi
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _showZoomPreview,
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: colors.soft,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: colors.hairline, width: 1.0),
                            ),
                            child: Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: SizedBox(
                                    width: 48,
                                    height: 48,
                                    child: widget.imageBytes != null
                                        ? Image.memory(
                                            widget.imageBytes!,
                                            fit: BoxFit.cover,
                                          )
                                        : (widget.imagePath != null
                                            ? AppFileImage(
                                                path: widget.imagePath!,
                                                fit: BoxFit.cover,
                                              )
                                            : Container(
                                                color: colors.hairline,
                                                child: const Icon(
                                                  Icons.photo_rounded,
                                                  color: Colors.white70,
                                                ),
                                              )),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Foto saat ini (tap: perbesar)',
                                        style: TextStyle(
                                          fontFamily: 'Figtree',
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white70,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        'Kode ${widget.kodeVerifikasi}',
                                        style: const TextStyle(
                                          fontFamily: 'Figtree',
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                          fontFeatures: [FontFeature.tabularFigures()],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(
                                  Icons.zoom_in_rounded,
                                  color: Colors.white54,
                                  size: 20,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Fallback notice (11c)
                        if (isFallback) ...[
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: colors.signal.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: colors.signal, width: 1.0),
                            ),
                            child: Text(
                              'Server AI offline. Foto tetap aman, coba lagi atau simpan untuk cek manual.',
                              style: TextStyle(
                                fontFamily: 'Figtree',
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: colors.signalText,
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],

                        // Main feedback section (Alasan AI / Catatan Sistem)
                        Text(
                          isLolos
                              ? 'Hasil verifikasi AI'
                              : (isFallback
                                  ? 'Catatan sistem'
                                  : 'Alasan AI menolak foto'),
                          style: TextStyle(
                            fontFamily: 'Figtree',
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: colors.body,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _result.alasan.isNotEmpty
                              ? _result.alasan
                              : (isLolos
                                  ? 'Foto memenuhi kriteria SOP.'
                                  : 'Foto belum memenuhi standar verifikasi.'),
                          style: const TextStyle(
                            fontFamily: 'Figtree',
                            fontSize: 13.5,
                            color: Colors.white,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Section 11a: Yang perlu diperbaiki
                        if (isBelumLolos && _result.poinGagal.isNotEmpty) ...[
                          Text(
                            'Yang perlu diperbaiki',
                            style: TextStyle(
                              fontFamily: 'Figtree',
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: colors.body,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ..._result.poinGagal.map((poin) => Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Padding(
                                      padding: EdgeInsets.only(top: 2),
                                      child: StatusMarker(
                                        status: TiketStatus.attention,
                                        size: 16,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        poin,
                                        style: const TextStyle(
                                          fontFamily: 'Figtree',
                                          fontSize: 13,
                                          color: Colors.white,
                                          height: 1.35,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              )),
                          const SizedBox(height: 8),
                        ],

                        // Section 11a: Tips agar lolos
                        if (isBelumLolos) ...[
                          Text(
                            'Tips agar lolos',
                            style: TextStyle(
                              fontFamily: 'Figtree',
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: colors.body,
                            ),
                          ),
                          const SizedBox(height: 8),
                          _buildBulletPoint(
                            'Pakai seragam resmi BSS, kemeja rapi berkerah, atau baju polo. Jaket dan hoodie tidak lolos.',
                            colors,
                          ),
                          const SizedBox(height: 6),
                          _buildBulletPoint(
                            'Tahan HP dengan mantap dan tap layar agar fokus, lalu foto ulang.',
                            colors,
                          ),
                          const SizedBox(height: 16),
                        ],

                        // Section 11b: Bagikan Laporan
                        if (isLolos &&
                            (widget.onShareWhatsApp != null ||
                                widget.onShareTelegram != null)) ...[
                          Text(
                            'Bagikan Laporan:',
                            style: TextStyle(
                              fontFamily: 'Figtree',
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: colors.body,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              if (widget.onShareWhatsApp != null)
                                Expanded(
                                  child: TiketPill(
                                    label: 'WhatsApp',
                                    icon: Icons.chat_rounded,
                                    kind: TiketPillKind.secondary,
                                    expand: true,
                                    onPressed: widget.onShareWhatsApp,
                                  ),
                                ),
                              if (widget.onShareWhatsApp != null &&
                                  widget.onShareTelegram != null)
                                const SizedBox(width: 10),
                              if (widget.onShareTelegram != null)
                                Expanded(
                                  child: TiketPill(
                                    label: 'Telegram',
                                    icon: Icons.send_rounded,
                                    kind: TiketPillKind.secondary,
                                    expand: true,
                                    onPressed: widget.onShareTelegram,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 16),
                        ],

                        // Section 11c: Analisa Ulang Button
                        if (isFallback && widget.onRetryAi != null) ...[
                          SizedBox(
                            width: double.infinity,
                            child: TiketPill(
                              label: _isRetrying
                                  ? 'Menganalisa Ulang...'
                                  : 'Analisa Ulang Foto Ini dengan AI',
                              icon: Icons.refresh_rounded,
                              kind: TiketPillKind.secondary,
                              expand: true,
                              onPressed: _isRetrying ? null : _handleRetry,
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],
                      ],
                    ),
                  ),
                ),

                // Bottom Action Bar
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                  decoration: BoxDecoration(
                    color: colors.bar,
                    border: Border(
                      top: BorderSide(color: colors.hairline, width: 1.0),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isLolos) ...[
                        SizedBox(
                          width: double.infinity,
                          child: TiketPill(
                            label: 'Simpan & Kirim Laporan',
                            kind: TiketPillKind.primary,
                            expand: true,
                            onPressed: widget.onSave,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: TiketPill(
                            label: 'Foto Ulang',
                            icon: Icons.camera_alt_rounded,
                            kind: TiketPillKind.secondary,
                            expand: true,
                            onPressed: widget.onRetake,
                          ),
                        ),
                      ] else if (isFallback) ...[
                        SizedBox(
                          width: double.infinity,
                          child: TiketPill(
                            label: 'Simpan Laporan (Perlu Cek Manual)',
                            kind: TiketPillKind.primary,
                            expand: true,
                            onPressed: widget.onSave,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: TiketPill(
                            label: 'Foto Ulang',
                            icon: Icons.camera_alt_rounded,
                            kind: TiketPillKind.secondary,
                            expand: true,
                            onPressed: widget.onRetake,
                          ),
                        ),
                      ] else ...[
                        SizedBox(
                          width: double.infinity,
                          child: TiketPill(
                            label: 'Foto Ulang',
                            icon: Icons.camera_alt_rounded,
                            kind: TiketPillKind.primary,
                            expand: true,
                            onPressed: widget.onRetake,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: TiketPill(
                            label: 'Batal / Tutup',
                            kind: TiketPillKind.secondary,
                            expand: true,
                            onPressed: widget.onCancel,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBulletPoint(String text, TiketColors colors) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          margin: const EdgeInsets.only(top: 6),
          width: 5,
          height: 5,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: colors.body,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontFamily: 'Figtree',
              fontSize: 12.5,
              color: colors.body,
              height: 1.35,
            ),
          ),
        ),
      ],
    );
  }
}
