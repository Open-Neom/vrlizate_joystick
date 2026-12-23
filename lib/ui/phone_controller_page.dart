import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:sint/sint.dart';
import 'package:vrlizate_commons/vrlizate_commons.dart'
    show VrDependencyBinder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vector_math/vector_math.dart' as vm;
import 'package:vrlizate/vrlizate.dart';
import 'package:vrlizate_cast/vrlizate_cast.dart';

import '../domain/models/vr_controller_connection_exception.dart';
import '../domain/models/vr_controller_connection_target.dart';
import '../domain/models/vr_controller_link_quality.dart';
import '../domain/models/vr_desktop_bridge_state.dart';
import '../domain/models/vr_joystick_ai_coprocessor.dart';
import '../domain/models/vr_steering_state.dart';
import '../domain/models/vr_tracking_marker_configuration.dart';
import '../domain/services/vr_auto_walk_lock_controller.dart';
import '../domain/services/vr_controller_link.dart';
import '../domain/services/vr_controller_mode_session.dart';
import '../domain/services/vr_controller_shake_detector.dart';
import '../domain/services/vr_controller_state_pacer.dart';
import '../domain/services/vr_flick_stick_controller.dart';
import '../domain/services/vr_inertial_trackball_controller.dart';
import '../domain/services/vr_joystick_camera_vision_service.dart';
import '../domain/services/vr_joystick_touch_intent_arbiter.dart';
import '../domain/services/vr_laser_steady_dwell_controller.dart';
import '../domain/services/vr_motion_look_controller.dart';
import '../domain/services/vr_one_handed_laser_detector.dart';
import '../domain/services/vr_passthrough_split_gesture_controller.dart';
import '../domain/services/vr_progressive_stick.dart';
import '../domain/services/vr_steering_controller.dart';
import '../domain/services/vr_web_socket_controller_link.dart';
import '../utils/constants/vr_joystick_constants.dart';
import '../utils/constants/vr_joystick_translation_constants.dart';
import '../utils/enums/remote_controller_mode.dart';
import '../utils/enums/vr_motion_capability.dart';
import '../utils/enums/vr_right_stick_look_mode.dart';
import 'nes_controller_layout.dart';
import 'phone_controller_sint_controller.dart';
import 'virtual_thumbstick.dart';
import 'vr_breakthrough_curtain_bar.dart';
import 'vr_driving_wheel_painter.dart';
import 'vr_laser_pointing_view.dart';
import 'vr_laser_slide_pad_painter.dart';
import 'vr_passthrough_curtain_overlay_painter.dart';
import 'vr_public_tracking_marker_page.dart';
import 'vr_wordsphere_search_sheet.dart';
import 'vr_yinyang_button_pair.dart';

/// Native Smartphone VR Controller & Joystick Screen.
///
/// Main modes:
/// 1. [RemoteControllerMode.joystick]: Virtual 2D analog thumbstick for smooth 3D walking/strafe
///    locomotion + ergonomic Gamepad button cluster (A, B, Trigger, Grip, Recenter).
/// 2. [RemoteControllerMode.driving]: Motion-only steering and inclination,
///    separate accelerator/brake pedals, and L/R camera-view buttons.
/// The smaller right control switches between vertical look and a laser pad.
/// The left stick owns walking and sustained-rim turning. A legacy laser initial mode is normalized
/// to joystick; the laser wire enum remains compatible with older controllers.
///
/// Roles:
/// - Supports [isChildRole] when paired via canonical deep link `vrlizate://pair?...`
///   from a Parent Visor.
class PhoneControllerPage extends StatefulWidget {
  final RemoteControllerMode initialMode;
  final String? targetHost;
  final int targetPort;
  final String? sessionToken;
  final VrTransportType transportType;
  final bool autoConnect;

  /// Optional layout shortcut. Posture still gates the pointer when false.
  /// Gravity cannot distinguish one hand from two, so normal gamepad users
  /// keep their chosen Vista/Laser controls unless a host opts into this.
  final bool autoSwitchToOneHandedLaser;
  final bool isChildRole;

  /// Enables the built-in LAN discovery, socket connection and manual Wi-Fi
  /// override. Set false for a controller supplied exclusively by an external
  /// transport such as Bluetooth LE through [linkConnector].
  final bool allowWifiConnection;

  /// Marks an external [linkConnector] as a Wi-Fi LAN link (such as Estación
  /// Dock UDP coordination) rather than Bluetooth LE, so transport icons,
  /// status labels, and 120 Hz pacing never masquerade as BLE.
  final bool externalLinkOverWifi;

  /// Optional provider-owned connection/authentication (for example BLE).
  /// On completion this page owns the link and closes it on disposal/retry.
  /// With no connector the existing authenticated WebSocket path is used.
  final Future<VrControllerLink> Function()? linkConnector;

  /// Human-readable transport/device label. Never put a token or URI here.
  final String? connectionLabel;
  final Duration connectionTimeout;

  /// Called after a connected/authenticated link is installed. Hosts may use
  /// this to remember the invitation in platform-backed secure storage. A null
  /// target identifies the external provider; otherwise it is the actual
  /// authenticated Wi-Fi destination, including a user-selected override.
  final ValueChanged<VrControllerConnectionTarget?>? onConnected;

  /// Credentials were explicitly rejected. The host should forget any saved
  /// invitation matching this target and offer a fresh QR, rather than retry an
  /// expired token. Null identifies the external provider, as in [onConnected].
  final ValueChanged<VrControllerConnectionTarget?>? onSessionExpired;

  /// Optional monotonic microsecond clock override for deterministic pacing tests.
  final int Function()? monotonicMicroseconds;

  /// Optional embedded AI co-processor allowing this Joystick smartphone (`2D`)
  /// to run local SAIA/GGUF inference on behalf of the Visor smartphone.
  final VrJoystickAiCoProcessor? aiCoProcessor;

  const PhoneControllerPage({
    super.key,
    this.initialMode = RemoteControllerMode.joystick,
    this.targetHost,
    this.targetPort = VrJoystickConstants.defaultServerPort,
    this.sessionToken,
    this.transportType = VrTransportType.localSocket,
    this.autoConnect = false,
    this.autoSwitchToOneHandedLaser = false,
    this.isChildRole = false,
    this.allowWifiConnection = true,
    this.externalLinkOverWifi = false,
    this.linkConnector,
    this.connectionLabel,
    this.connectionTimeout = const Duration(seconds: 4),
    this.onConnected,
    this.onSessionExpired,
    this.monotonicMicroseconds,
    this.aiCoProcessor,
  });

  @override
  State<PhoneControllerPage> createState() => _PhoneControllerPageState();
}

/// A separate, unmirrored diagnostic plot avoids claiming pixel registration
/// against device-specific mirrored GPU camera previews.
class _BodyLandmarkDiagnosticPainter extends CustomPainter {
  const _BodyLandmarkDiagnosticPainter(this.landmarks);
  final List<VrBodyLandmark> landmarks;

  static const _bones = <(int, int)>[
    (11, 12),
    (11, 13),
    (13, 15),
    (12, 14),
    (14, 16),
    (11, 23),
    (12, 24),
    (23, 24),
    (23, 25),
    (25, 27),
    (24, 26),
    (26, 28),
    (27, 29),
    (29, 31),
    (28, 30),
    (30, 32),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF080816),
    );
    final points = <int, VrBodyLandmark>{
      for (final landmark in landmarks)
        if (landmark.inFrameLikelihood >= .5 &&
            landmark.u >= 0 &&
            landmark.u <= 1 &&
            landmark.v >= 0 &&
            landmark.v <= 1)
          landmark.type: landmark,
    };
    Offset location(VrBodyLandmark point) =>
        Offset(point.u * size.width, point.v * size.height);
    final paint = Paint()
      ..color = const Color(0xFF10B981)
      ..strokeWidth = 1.5;
    for (final (start, end) in _bones) {
      final a = points[start];
      final b = points[end];
      if (a != null && b != null) {
        canvas.drawLine(location(a), location(b), paint);
      }
    }
    paint.color = const Color(0xFF7DD3FC);
    for (final point in points.values) {
      canvas.drawCircle(location(point), 2.5, paint);
    }
  }

  @override
  bool shouldRepaint(_BodyLandmarkDiagnosticPainter oldDelegate) =>
      !identical(landmarks, oldDelegate.landmarks);
}

class _PhoneControllerPageState extends State<PhoneControllerPage>
    with WidgetsBindingObserver {
  late final String _controllerTag =
      'phone_controller_${identityHashCode(this)}';
  late final PhoneControllerSintController _ui = Sint.put(
    PhoneControllerSintController(),
    tag: _controllerTag,
  );
  bool _disposing = false;

  void _commitUi(
    VoidCallback mutate, {
    bool shell = false,
    bool connection = false,
    bool controls = false,
    bool driving = false,
    bool laser = false,
    bool wordsphere = false,
    bool passthrough = false,
    bool settings = false,
    bool telemetry = false,
  }) {
    if (_disposing) return;
    _ui.commit(
      mutate,
      shell: shell,
      connection: connection,
      controls: controls,
      driving: driving,
      laser: laser,
      wordsphere: wordsphere,
      passthrough: passthrough,
      settings: settings,
      telemetry: telemetry,
    );
  }

  final TextEditingController _ipController = TextEditingController(
    text: VrJoystickConstants.defaultIpPrefix,
  );

  VrControllerLink? _socket;
  StreamSubscription<Object?>? _linkSubscription;
  RawDatagramSocket? _udpListener;
  StreamSubscription<GyroscopeEvent>? _gyroSub;
  Timer? _streamTimer;
  Timer? _connectionTimeout;
  Timer? _reconnectTimer;
  Timer? _recenterResetTimer;
  Timer? _drivingActionTimer;
  Completer<VrControllerLink>? _pendingConnection;

  bool _isConnected = false;
  bool _isConnecting = false;
  bool _isForeground = true;
  bool _targetEdited = false;
  bool _useWifiOverride = false;
  String? _discoveredHost;
  late int _targetPort;
  int _connectionGeneration = 0;
  bool _reconnectEnabled = false;
  int _reconnectAttempt = 0;
  static const _reconnectDelays = [
    Duration(milliseconds: 350),
    Duration(milliseconds: 900),
    Duration(milliseconds: 1800),
    Duration(seconds: 3),
    Duration(seconds: 5),
  ];
  int _socketGeneration = 0;
  int _effectivePassthroughRevision = -1;
  bool _hasEffectivePassthroughState = false;
  double _reportedPassthroughMix = 0;
  double? _pendingPassthroughMix;
  final _passthroughSettingsRevision = ValueNotifier<int>(0);
  final Set<int> _exclusiveControlPointers = {};
  int _surfaceEpoch = 0;
  // mounted remains true while descendants dispose their gesture recognizers.
  // Those recognizers can synchronously call onTapCancel under the tree lock.
  bool _surfaceMounted = true;
  final _hostModeSession = VrControllerModeSession();
  RemoteControllerMode? _lastHostMode;

  /// Per-button captions sent by the host for the active experience; empty
  /// means the generic role labels. Keyed A/B/X/Y/L/R/GRIP.
  Map<String, String> _hostActions = const {};
  Uri? _castOffer;
  bool _castAutoEnabled = true;
  final ValueNotifier<Uri?> _castPreview = ValueNotifier(null);
  int _castGeneration = 0;
  bool _castDialogOpen = false;
  VrDesktopBridgeState? _desktopBridge;
  int _desktopBridgeRevision = -1;
  static const MethodChannel _deviceCapabilitiesChannel = MethodChannel(
    'vrlizate/device_capabilities',
  );
  bool? _deviceHasHardwareGyroscope;
  bool? _deviceHasConcurrentCameras;
  bool _deviceIsLowRam = false;
  VrObservableControllerLink? _observableLink;
  VrControllerLinkQuality? _linkQuality;
  String? _dismissedAdvisoryCode;
  int _streamIntervalMs = 16;
  double _lastPaintedLaserDwellProgress = -1.0;

  /// Generic role of each button, shown until a host captions it. Must match
  /// the host runner: X cycles modes, Y is the special action, L utility, R
  /// the game trigger.
  static const _defaultActions = {
    VrJoystickConstants.actionKeyA: VrJoystickTranslationConstants.actionSelect,
    VrJoystickConstants.actionKeyB:
        VrJoystickTranslationConstants.actionBackCancel,
    VrJoystickConstants.actionKeyX:
        VrJoystickTranslationConstants.actionChangeMode,
    VrJoystickConstants.actionKeyY:
        VrJoystickTranslationConstants.actionSpecial,
    VrJoystickConstants.actionKeyL:
        VrJoystickTranslationConstants.actionUtility,
    VrJoystickConstants.actionKeyR:
        VrJoystickTranslationConstants.actionTrigger,
    VrJoystickConstants.actionKeyGrip:
        VrJoystickTranslationConstants.actionGrip,
  };

  String _actionLabel(String key) =>
      _hostActions[key] ?? _defaultActions[key] ?? key;
  Size? _joystickSize;
  Size? _nesSize;
  EdgeInsets? _nesInsets;
  EdgeInsets? _joystickInsets;
  bool _settingsOpen = false;
  Vr2dYinYangDeckLayout? _deckLayout;
  VrControllerConnectionTarget? _lastTarget;
  VrControllerConnectionTarget? _socketTarget;
  String _status = VrJoystickTranslationConstants.statusSearchingWifi;

  late RemoteControllerMode _activeMode;
  final VrSteeringController _steering = VrSteeringController();
  final Stopwatch _rawStopwatch = Stopwatch()..start();
  int get _nowUs =>
      widget.monotonicMicroseconds?.call() ?? _rawStopwatch.elapsedMicroseconds;
  VrMotionCapability _motionCapability = VrMotionCapability.checking;
  int? _lastMotionUs;
  int _lastDrivingTickUs = 0;
  int _lastDrivingPaintUs = 0;
  VrSteeringState? _lastPaintedDrivingState;
  bool _throttlePedalHeld = false;
  bool _brakePedalHeld = false;
  final _statePacer = VrControllerStatePacer();

  // Dual Joystick state
  double _stickX = 0.0;
  double _stickY = 0.0;
  double _dpadX = 0.0;
  double _dpadY = 0.0;
  bool _moveAtEdge = false;
  bool _rightLaser = false;
  // Horizontal + vertical right-stick look enabled by default so the right
  // thumbstick on the Joystick smartphone can turn left/right as well as pitch.
  bool _horizontalLookEnabled = true;
  double _lookX = 0.0; // Horizontal turn rate from the right thumbstick.
  double _lookY = 0.0; // 180° Vertical tilt (pitch)
  final _moveResponse = VrProgressiveStick();
  final _lookResponse = VrProgressiveStick(initialGain: .45, maxGain: .8);
  final _motionLook = VrMotionLookController();
  final VrJoystickTouchIntentArbiter _touchIntentArbiter =
      VrJoystickTouchIntentArbiter();
  final VirtualThumbstickController _moveStickController =
      VirtualThumbstickController();
  final VirtualThumbstickController _lookStickController =
      VirtualThumbstickController();
  final Map<int, Timer> _buttonDeferTimers = <int, Timer>{};
  final Map<int, Offset> _buttonDownGlobalPositions = <int, Offset>{};
  final Map<int, bool> _stickHaloActiveWings = <int, bool>{};
  bool _lookStickHeld = false;
  bool _motionLookEnabled = true;
  double _laserStickX = 0.0; // Laser pointer horizontal steering
  double _laserStickY = 0.0; // Laser pointer vertical steering
  double _laserYaw = 0.0;
  double _laserPitch = 0.0;
  bool _isLaserSlideActive = false;
  int? _laserSlidePointer;
  double _laserSlideNormX = 0.0;
  double _laserSlideNormY = 0.0;
  bool _recenterTriggered = false;

  // Haptic feedback / vibration state
  bool _hapticsEnabled = true;
  Timer? _connectionHapticTimer;

  void _hapticClick() {
    if (_hapticsEnabled) HapticFeedback.selectionClick();
  }

  void _hapticLight() {
    if (_hapticsEnabled) HapticFeedback.lightImpact();
  }

  void _hapticMedium() {
    if (_hapticsEnabled) HapticFeedback.mediumImpact();
  }

  void _hapticDoublePulse() {
    _connectionHapticTimer?.cancel();
    _connectionHapticTimer = null;
    if (_hapticsEnabled) {
      HapticFeedback.heavyImpact();
      _connectionHapticTimer = Timer(const Duration(milliseconds: 140), () {
        _connectionHapticTimer = null;
        if (mounted && _isForeground && _isConnected && _hapticsEnabled) {
          HapticFeedback.heavyImpact();
        }
      });
    }
  }

  // Shake & One-Handed Laser detection state
  bool _shakeToToggleEnabled = true;
  bool _controllerVisible = true;
  final _shakeDetector = VrControllerShakeDetector();
  final _oneHandedLaserDetector = VrOneHandedLaserDetector();
  bool _lastPaintedPointerPoseReady = false;
  bool get _pointerPoseReady =>
      _isForeground &&
      !_settingsOpen &&
      !_castDialogOpen &&
      !_wordsphereSearchSheetVisible &&
      _oneHandedLaserDetector.posture.isReadyAt(_nowUs);
  bool get _laserInteractionReady => _pointerPoseReady && _controllerVisible;
  final _laserSteadyDwell = VrLaserSteadyDwellController();
  final ValueNotifier<int> _laserAimViewRevision = ValueNotifier<int>(0);
  final _passthroughGesture = VrPassthroughSplitGestureController();
  final _visionService = VrJoystickCameraVisionService();
  VrTrackingMarkerConfiguration? _trackingMarkerConfiguration;
  bool _cameraSettingsBusy = false;
  bool _showAuxiliaryCameraPreview = false;
  int _lastVisionTelemetryUs = 0;
  int _lastMiniFrameVisionUs = 0;
  // A camera permission granted for another feature is not a request to
  // start tracking. Only resume on a reconnect after opting in on this page.
  bool _joystickHandsRequested = false;
  int? _lastFrontHandCaptureUs;
  int _lastPassthroughHapticBucket = 0;
  bool _spatialHudVisible = false;
  double _lastSentPassthroughMix = 0.0;
  bool _lastSentSpatialHudVisible = false;
  final TextEditingController _wordsphereTextController =
      TextEditingController();
  late final VrSearchPadController _wordsphereController =
      VrSearchPadController.create(textController: _wordsphereTextController);
  bool _wordsphereSearchSheetVisible = false;
  String? _activeSearchQuery;
  bool _searchSubmittedPulse = false;
  Timer? _laserClickPulseTimer;
  Timer? _searchSubmitPulseTimer;
  double _lastGyroOmegaMag = 0.0;
  StreamSubscription<AccelerometerEvent>? _accelSub;

  // Buttons state
  bool _triggerActive = false;
  bool _actionActive = false;
  bool _btnAActive = false;
  bool _btnBActive = false;
  bool _btnXActive = false;
  bool _btnYActive = false;
  bool _btnLActive = false;
  bool _btnRActive = false;
  bool _btnZLActive = false;
  bool _turboLocked = false;
  bool _btnZRActive = false;
  bool _btnGripActive = false;
  bool _stickClickActive = false;
  Timer? _gripHoldTimer;
  Timer? _stickClickPulseTimer;

  // Open-source inspired ergonomics & look controllers
  bool _dynamicTouchOriginEnabled = true;
  bool _cardinalDetentsEnabled = true;
  bool _autoWalkLockEnabled = true;
  VrRightStickLookMode _rightStickLookMode =
      VrRightStickLookMode.smoothDualAxis;
  final VrAutoWalkLockController _leftAutoWalkController =
      VrAutoWalkLockController();
  final VrAutoWalkLockController _rightStickClickDetector =
      VrAutoWalkLockController();
  final VrFlickStickController _flickStickController = VrFlickStickController();
  final VrInertialTrackballController _inertialTrackballController =
      VrInertialTrackballController();
  double _rawLookX = 0.0;
  double _rawLookY = 0.0;

  // Laser aim belongs to touch; wheel motion must never rotate the pointer.
  vm.Quaternion _orientation = vm.Quaternion.identity();
  vm.Quaternion _wheelOrientation = vm.Quaternion.identity();
  final vm.Vector3 _angularVelocity = vm.Vector3.zero();
  DateTime? _lastGyroTime;
  int _sequence = 0;

  @override
  void initState() {
    super.initState();
    VrDependencyBinder.ensureNavigationRegistered();
    VrJoystickTranslationConstants.registerTranslations();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _isForeground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _reconnectEnabled =
        widget.autoConnect &&
        (widget.linkConnector != null ||
            (widget.allowWifiConnection &&
                widget.targetHost?.isNotEmpty == true));
    _activeMode = widget.initialMode == RemoteControllerMode.laser
        ? RemoteControllerMode.joystick
        : widget.initialMode;
    _targetPort = widget.targetPort;
    _loadSavedHaptics();
    if (widget.linkConnector != null) {
      _status =
          '${VrJoystickTranslationConstants.statusUnpairedPrefix}$_externalConnectionLabel';
    } else if (!widget.allowWifiConnection) {
      _status = _bluetoothPairingNotice;
    } else if (widget.targetHost != null && widget.targetHost!.isNotEmpty) {
      _ipController.text = widget.targetHost!;
      _status =
          '${VrJoystickTranslationConstants.statusUnpairedPrefix}${widget.targetHost}${VrJoystickConstants.colonSeparator}$_targetPort';
    } else {
      _loadSavedIp();
    }
    if (widget.allowWifiConnection &&
        widget.linkConnector == null &&
        (widget.targetHost == null || widget.targetHost!.isEmpty)) {
      _startUdpAutoDiscovery();
    }
    _startGyroTracking();
    _startShakeDetection();
    _syncImuSubscriptions();
    unawaited(_probeLocalHardwareCapabilities());
    _visionService.addListener(_onVisionServiceUpdated);
    unawaited(_visionService.start());

    // Lock to horizontal (landscape) mode for ergonomic dual-hand controller gameplay
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    if (widget.autoConnect &&
        (widget.linkConnector != null ||
            (widget.allowWifiConnection &&
                widget.targetHost != null &&
                widget.targetHost!.isNotEmpty))) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_isConnected && !_isConnecting) {
          _connect();
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant PhoneControllerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.targetHost != widget.targetHost ||
        oldWidget.targetPort != widget.targetPort ||
        oldWidget.sessionToken != widget.sessionToken ||
        oldWidget.linkConnector != widget.linkConnector) {
      _clearCast();
    }
    if (oldWidget.allowWifiConnection && !widget.allowWifiConnection) {
      final wasWifi =
          _useWifiOverride ||
          _socketTarget != null ||
          (oldWidget.linkConnector == null && _isConnecting);
      _udpListener?.close();
      _udpListener = null;
      _useWifiOverride = false;
      _lastTarget = null;
      _discoveredHost = null;
      _ipController.clear();
      if (!_usesExternalLink) _stopAutomaticReconnect();
      if (wasWifi) {
        _stopAutomaticReconnect();
        _cancelPendingConnection();
        _releaseInputs(send: true);
        final socket = _socket;
        _socket = null;
        _socketTarget = null;
        _linkSubscription?.cancel();
        _linkSubscription = null;
        _isConnected = false;
        _isConnecting = false;
        if (socket != null) unawaited(_closeLink(socket));
        _status = _bluetoothPairingNotice;
      }
      if (!_isConnected && !_isConnecting) {
        _status = _usesExternalLink
            ? '${VrJoystickTranslationConstants.statusUnpairedPrefix}$_externalConnectionLabel'
            : _bluetoothPairingNotice;
      }
    }
  }

  bool get _hasDualHandTouchActive =>
      _stickX.abs() > 0.05 ||
      _stickY.abs() > 0.05 ||
      _lookStickHeld ||
      _isLaserSlideActive ||
      _btnAActive ||
      _btnBActive ||
      _btnXActive ||
      _btnYActive ||
      _btnLActive ||
      _btnRActive ||
      _btnZLActive ||
      _turboLocked ||
      _btnZRActive ||
      _btnGripActive;

  void _startShakeDetection() {
    try {
      _accelSub =
          accelerometerEventStream(
            samplingPeriod: const Duration(milliseconds: 20),
          ).listen(
            (AccelerometerEvent event) {
              if (!mounted || !_isForeground) return;
              final nowUs = _nowUs;
              _oneHandedLaserDetector.posture.updateGravity(
                event.x,
                event.y,
                event.z,
                nowUs,
              );
              // Driving tilt remains available when shake-to-hide is disabled.
              _steering.updateGravity(event.x, event.y, event.z, nowUs);
              _motionLook.updateGravity(event.x, event.y, event.z, nowUs);
              if (_visionService.enableHardwareCameraStream ||
                  _visionService.enableUltrasonicRanging ||
                  _visionService.bodyDetectionEnabled ||
                  _visionService.handDetectionEnabled) {
                _visionService.updateImuGravity(event.x, event.y, event.z);
              }
              if (!_settingsOpen && !_castDialogOpen) {
                if (widget.autoSwitchToOneHandedLaser &&
                    _activeMode == RemoteControllerMode.joystick &&
                    _oneHandedLaserDetector.shouldSwitchToLaser(
                      gx: event.x,
                      gy: event.y,
                      gz: event.z,
                      omegaMagnitude: _lastGyroOmegaMag,
                      dualTouchActive: _hasDualHandTouchActive,
                      timestampUs: nowUs,
                    )) {
                  _commitUi(() {
                    _releaseInputs();
                    _surfaceEpoch++;
                    _activeMode = RemoteControllerMode.laser;
                    _laserSteadyDwell.reset();
                    _status =
                        VrJoystickTranslationConstants.statusLaserOneHandReady;
                  }, shell: true, connection: true, laser: true);
                  _hapticMedium();
                  _sendState(force: true);
                  return;
                }
                if (widget.autoSwitchToOneHandedLaser &&
                    _activeMode == RemoteControllerMode.laser &&
                    !_wordsphereSearchSheetVisible &&
                    _oneHandedLaserDetector.isOneHandedLaserActive &&
                    _oneHandedLaserDetector.shouldReturnToJoystick(
                      gx: event.x,
                      gy: event.y,
                      gz: event.z,
                      timestampUs: nowUs,
                    )) {
                  _commitUi(() {
                    _releaseInputs();
                    _surfaceEpoch++;
                    _activeMode = RemoteControllerMode.joystick;
                    _laserSteadyDwell.reset();
                  }, shell: true, connection: true, laser: true);
                  _hapticMedium();
                  _sendState(force: true);
                  return;
                }
              }
              if (_lookStickHeld) {
                _shakeDetector.reset();
                return;
              }
              if (_settingsOpen || !_shakeToToggleEnabled) return;
              if (_shakeDetector.addSample(event.x, event.y, event.z, nowUs)) {
                _onShakeDetected();
              }
            },
            onError: (_) {
              _oneHandedLaserDetector.posture.reset();
              _steering.clearGravity();
              _motionLook.reset();
            },
          );
    } catch (_) {}
  }

  void _onShakeDetected() {
    _hapticDoublePulse();
    _setControllerVisible(!_controllerVisible);
  }

  void _setControllerVisible(bool visible) {
    _commitUi(() => _controllerVisible = visible, laser: true, settings: true);
    _sendState();
  }

  Future<void> _loadSavedHaptics() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedHaptics = prefs.getBool(
        VrJoystickConstants.prefKeyHapticsEnabled,
      );
      final savedMotionLook = prefs.getBool(
        VrJoystickConstants.prefKeyMotionLookEnabled,
      );
      final savedDynamicOrigin = prefs.getBool(
        VrJoystickConstants.prefKeyDynamicTouchOrigin,
      );
      final savedCardinalDetents = prefs.getBool(
        VrJoystickConstants.prefKeyCardinalDetentsEnabled,
      );
      final savedAutoWalkLock = prefs.getBool(
        VrJoystickConstants.prefKeyAutoWalkLockEnabled,
      );
      final savedLookModeName = prefs.getString(
        VrJoystickConstants.prefKeyRightStickLookMode,
      );
      if (mounted) {
        _commitUi(() {
          if (savedHaptics != null) _hapticsEnabled = savedHaptics;
          if (savedMotionLook != null) _motionLookEnabled = savedMotionLook;
          if (savedDynamicOrigin != null) {
            _dynamicTouchOriginEnabled = savedDynamicOrigin;
          }
          if (savedCardinalDetents != null) {
            _cardinalDetentsEnabled = savedCardinalDetents;
          }
          if (savedAutoWalkLock != null) {
            _autoWalkLockEnabled = savedAutoWalkLock;
            if (!_autoWalkLockEnabled) _leftAutoWalkController.reset();
          }
          if (savedLookModeName != null) {
            for (final mode in VrRightStickLookMode.values) {
              if (mode.name == savedLookModeName) {
                _rightStickLookMode = mode;
                break;
              }
            }
          }
          // Preference loading must never activate a gesture already held.
          if (!_motionLookEnabled) {
            _motionLook.setActive(false, _nowUs);
          }
        }, settings: true, controls: true);
      }
    } catch (_) {}
  }

  Future<void> _persistHaptics(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(VrJoystickConstants.prefKeyHapticsEnabled, enabled);
    } catch (_) {}
  }

  Future<void> _persistMotionLook(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(
        VrJoystickConstants.prefKeyMotionLookEnabled,
        enabled,
      );
    } catch (_) {}
  }

  Future<void> _persistBoolPref(String key, bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, value);
    } catch (_) {}
  }

  Future<void> _persistRightStickLookMode(VrRightStickLookMode mode) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        VrJoystickConstants.prefKeyRightStickLookMode,
        mode.name,
      );
    } catch (_) {}
  }

  void _pulseStickClick() {
    _stickClickPulseTimer?.cancel();
    _commitUi(() {
      _stickClickActive = true;
    }, controls: true);
    _hapticMedium();
    _sendState(force: true);
    _stickClickPulseTimer = Timer(
      const Duration(
        milliseconds: VrJoystickConstants.stickClickPulseDurationMs,
      ),
      () {
        if (!mounted) return;
        _commitUi(() {
          _stickClickActive = false;
        }, controls: true);
        _sendState(force: true);
      },
    );
  }

  Future<void> _loadSavedIp() async {
    if (!widget.allowWifiConnection) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedIp = prefs.getString(VrJoystickConstants.prefKeyHostIp);
      if (mounted &&
          widget.allowWifiConnection &&
          !_targetEdited &&
          _discoveredHost == null &&
          savedIp != null &&
          savedIp.isNotEmpty) {
        _commitUi(() {
          _ipController.text = savedIp;
        }, connection: true);
      }
    } catch (_) {}
  }

  void _startUdpAutoDiscovery() async {
    if (!widget.allowWifiConnection) return;
    try {
      RawDatagramSocket socket;
      try {
        socket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          VrJoystickConstants.udpDiscoveryPort,
          reuseAddress: true,
          reusePort: !Platform.isWindows && !Platform.isAndroid,
        );
      } catch (_) {
        socket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          VrJoystickConstants.udpDiscoveryPort,
          reuseAddress: true,
        );
      }
      if (!mounted || !widget.allowWifiConnection) {
        socket.close();
        return;
      }
      _udpListener = socket;
      socket.listen((event) {
        if (event == RawSocketEvent.read) {
          final datagram = socket.receive();
          if (mounted &&
              _isForeground &&
              datagram != null &&
              datagram.data.length <= 2048 &&
              !_isConnected &&
              !_isConnecting) {
            try {
              final msg = utf8.decode(datagram.data);
              final json = jsonDecode(msg);
              if (json is Map<String, dynamic> &&
                  json[VrJoystickConstants.fieldService] ==
                      VrJoystickConstants.udpServiceId) {
                final port = json[VrJoystickConstants.fieldPort];
                if (port is! int || port < 1 || port > 65535) return;
                // Discovery is an unauthenticated hint. Trust the datagram's
                // actual source for display, never its advertised IP/token.
                final hostIp = datagram.address.address;
                if (_reconnectEnabled &&
                    _lastTarget != null &&
                    hostIp == _lastTarget!.host) {
                  // The paired visor just announced itself back on LAN —
                  // cancel any backoff delay and reconnect immediately!
                  _reconnectTimer?.cancel();
                  _reconnectTimer = null;
                  _reconnectAttempt = 0;
                  _scheduleReconnect(immediately: true);
                } else if (!_targetEdited && _discoveredHost == null) {
                  _commitUi(() {
                    _discoveredHost = hostIp;
                    _targetPort = port;
                    _ipController.text = hostIp;
                    _status =
                        '${VrJoystickTranslationConstants.statusVisorDetectedPrefix}$hostIp${VrJoystickConstants.colonSeparator}$port${VrJoystickTranslationConstants.statusVisorDetectedSuffix}';
                  }, connection: true);
                }
              }
            } catch (_) {}
          }
        }
      });
    } catch (e) {
      debugPrint('${VrJoystickConstants.udpListenerLogPrefix}$e');
    }
  }

  void _startGyroTracking() {
    try {
      _gyroSub =
          gyroscopeEventStream(
            samplingPeriod: const Duration(milliseconds: 16),
          ).listen(
            (GyroscopeEvent event) {
              if (!mounted || !_isForeground) return;
              if (!event.x.isFinite ||
                  !event.y.isFinite ||
                  !event.z.isFinite ||
                  event.x.abs() > 100 ||
                  event.y.abs() > 100 ||
                  event.z.abs() > 100) {
                _lastGyroOmegaMag = 0.0;
                // Rejecting a sample must not leave the previous turn rate
                // alive until the sensor watchdog expires. Keep thumb input.
                if (_activeMode == RemoteControllerMode.joystick) {
                  _motionLook.reset();
                  _updateJoystick();
                  _sendState(force: true);
                }
                return;
              }
              _lastMotionUs = _nowUs;
              _lastGyroOmegaMag = math.sqrt(
                event.x * event.x + event.y * event.y + event.z * event.z,
              );
              _setMotionCapability(VrMotionCapability.available);
              if (_activeMode == RemoteControllerMode.joystick &&
                  _lookStickHeld &&
                  _motionLookEnabled &&
                  !_settingsOpen) {
                _motionLook.updateGyroscope(
                  event.x,
                  event.y,
                  event.z,
                  _lastMotionUs!,
                  sensorTimeUs: event.timestamp.microsecondsSinceEpoch,
                );
              }
              if (_activeMode == RemoteControllerMode.laser) {
                if (!_laserInteractionReady) {
                  _lastGyroTime = event.timestamp;
                  _angularVelocity.setZero();
                  return;
                }
                final now = event.timestamp;
                if (_lastGyroTime != null) {
                  final dt =
                      (now.difference(_lastGyroTime!).inMicroseconds) / 1e6;
                  if (dt > 0 && dt < 0.25) {
                    _angularVelocity.setValues(event.x, event.y, event.z);
                    final posture = _oneHandedLaserDetector.posture;
                    final deltaYaw =
                        posture.yawRate(event.x, event.y, event.z) * dt;
                    final deltaPitch = posture.pitchRate(event.x, event.y) * dt;
                    _laserYaw = (_laserYaw + deltaYaw).clamp(
                      -VrJoystickConstants.laserMaxYawRadians,
                      VrJoystickConstants.laserMaxYawRadians,
                    );
                    _laserPitch = (_laserPitch + deltaPitch).clamp(
                      -VrJoystickConstants.laserMaxPitchRadians,
                      VrJoystickConstants.laserMaxPitchRadians,
                    );
                    _laserStickX =
                        (_laserYaw / VrJoystickConstants.laserMaxYawRadians)
                            .clamp(-1.0, 1.0);
                    _laserStickY =
                        (_laserPitch /
                                VrJoystickConstants.laserMaxPitchRadians)
                            .clamp(-1.0, 1.0);
                    _laserSlideNormX = _laserStickX;
                    _laserSlideNormY = -_laserStickY;
                    final qYaw = vm.Quaternion.axisAngle(
                      vm.Vector3(0, 1, 0),
                      -_laserYaw,
                    );
                    final qPitch = vm.Quaternion.axisAngle(
                      vm.Vector3(1, 0, 0),
                      _laserPitch,
                    );
                    _orientation = (qYaw * qPitch).normalized();
                    _laserAimViewRevision.value++;
                    _sendState();
                  }
                }
                _lastGyroTime = now;
                return;
              }
              if (_activeMode != RemoteControllerMode.driving) {
                // Only the touch pad owns laser aim, including after release.
                // Relative phone deflection requests a sustained look rate
                // through lookX/Y; it never owns the pointer pose.
                _angularVelocity.setZero();
                _lastGyroTime = null;
                return;
              }
              final now = event.timestamp;
              if (_lastGyroTime != null) {
                final dt =
                    (now.difference(_lastGyroTime!).inMicroseconds) / 1e6;
                if (dt > 0 && dt < 0.2) {
                  final omega = vm.Vector3(event.x, event.y, event.z);
                  final angle = omega.length * dt;
                  if (angle > 1e-4) {
                    final axis = omega.normalized();
                    final deltaQ = vm.Quaternion.axisAngle(axis, angle);
                    _wheelOrientation = (_wheelOrientation * deltaQ)
                        .normalized();
                  }
                }
              }
              _lastGyroTime = now;
              _steering.updateOrientation(_wheelOrientation);
            },
            onError: (_) {
              _lastGyroOmegaMag = 0.0;
              _motionLook.reset();
              _angularVelocity.setZero();
              _lastGyroTime = null;
              _setMotionCapability(VrMotionCapability.unavailable);
            },
          );
    } catch (_) {
      _setMotionCapability(VrMotionCapability.unavailable);
    }

    // Sample controls at 60 Hz (or 120 Hz on upgraded Pro 5/6 GHz links). The
    // sender paces analog updates and keeps idle links alive without
    // serializing/transmitting identical state each tick.
    _restartStreamTimer(16);
  }

  Future<void> _probeLocalHardwareCapabilities() async {
    try {
      Map<Object?, Object?>? raw;
      if (!kIsWeb) {
        final directBridge = VrDirectDeviceBridge.instance;
        final isDirectAndroid =
            defaultTargetPlatform == TargetPlatform.android &&
            directBridge.androidOpenXrHandlesSync() != null;
        final isDirectIos =
            defaultTargetPlatform == TargetPlatform.iOS && Platform.isIOS;
        if (isDirectAndroid || isDirectIos) {
          raw = directBridge.readDeviceCapabilitiesSync();
        }
      }
      final channelRaw =
          raw ?? await _deviceCapabilitiesChannel.invokeMethod<Object?>('read');
      if (!mounted || channelRaw is! Map) return;
      final map = channelRaw;
      final hasGyro = map['hasHardwareGyroscope'];
      final hasCam3 = map['hasConcurrentCameras'];
      final ramMb = map['totalRamMb'];
      final lowRam =
          map['isLowRamDevice'] == true || (ramMb is int && ramMb <= 4200);
      _commitUi(() {
        if (hasGyro is bool) _deviceHasHardwareGyroscope = hasGyro;
        if (hasCam3 is bool) _deviceHasConcurrentCameras = hasCam3;
        _deviceIsLowRam = lowRam;
        if (_deviceIsLowRam && _castPreview.value == null) {
          _castAutoEnabled = false;
        }
        if (_deviceHasHardwareGyroscope == false) {
          _motionLookEnabled = false;
          _motionLook.setActive(false, _nowUs);
        }
      }, settings: true, connection: true);
      if (_deviceHasHardwareGyroscope == false) {
        await _gyroSub?.cancel();
        _gyroSub = null;
        _setMotionCapability(VrMotionCapability.unavailable);
      } else {
        _syncImuSubscriptions();
      }
    } catch (_) {
      // Optional native probe; widget tests and platforms without the channel
      // retain default capabilities.
    }
  }

  void _syncImuSubscriptions() {
    final needGyro =
        _isForeground &&
        _deviceHasHardwareGyroscope != false &&
        _activeMode != RemoteControllerMode.nes;
    final gyro = _gyroSub;
    if (gyro != null) {
      if (needGyro && gyro.isPaused) {
        _lastGyroTime = null;
        gyro.resume();
      } else if (!needGyro && !gyro.isPaused) {
        gyro.pause();
        _lastGyroOmegaMag = 0.0;
        _lastGyroTime = null;
      }
    }

    final needAccel =
        _isForeground &&
        (_activeMode != RemoteControllerMode.nes || _shakeToToggleEnabled);
    final accel = _accelSub;
    if (accel != null) {
      if (needAccel && accel.isPaused) {
        accel.resume();
      } else if (!needAccel && !accel.isPaused) {
        accel.pause();
      }
    }
  }

  void _restartStreamTimer(int intervalMs) {
    final clamped = intervalMs.clamp(8, 33);
    if (_streamTimer != null && _streamIntervalMs == clamped) return;
    _streamIntervalMs = clamped;
    _streamTimer?.cancel();
    _streamTimer = Timer.periodic(Duration(milliseconds: clamped), (_) {
      if (!mounted || !_isForeground) return;
      final activeSocket = _socket;
      if (_isConnected && activeSocket != null && !activeSocket.isOpen) {
        _onDisconnected(activeSocket);
        return;
      }
      final now = _nowUs;
      final dtSeconds = (now - _lastDrivingTickUs) / 1e6;
      final pointerReady = _laserInteractionReady;
      if (pointerReady != _lastPaintedPointerPoseReady) {
        _lastPaintedPointerPoseReady = pointerReady;
        _commitUi(() {
          if (!pointerReady) {
            _laserSteadyDwell.reset();
            if (_laserClickPulseTimer != null) {
              _laserClickPulseTimer!.cancel();
              _laserClickPulseTimer = null;
              _triggerActive = false;
              _btnAActive = false;
            }
          }
        }, laser: true, controls: true);
      }
      if (_activeMode == RemoteControllerMode.joystick) {
        _updateJoystick(elapsed: dtSeconds, nowUs: now);
      }
      if (now - (_lastMotionUs ?? 0) > 2000000) {
        _lastGyroOmegaMag = 0.0;
        _setMotionCapability(VrMotionCapability.unavailable);
      }
      if (_activeMode == RemoteControllerMode.laser) {
        final triggered = _laserSteadyDwell.update(
          angularSpeedRadiansPerSec: _lastGyroOmegaMag,
          dtSeconds: dtSeconds,
          paused:
              !pointerReady ||
              _motionCapability != VrMotionCapability.available,
        );
        if (triggered) {
          _lastPaintedLaserDwellProgress = _laserSteadyDwell.progress;
          _pulseLaserClick();
        } else if (now - _lastDrivingPaintUs >= 33333 &&
            (_laserSteadyDwell.progress - _lastPaintedLaserDwellProgress)
                    .abs() >=
                0.005) {
          _lastDrivingPaintUs = now;
          _lastPaintedLaserDwellProgress = _laserSteadyDwell.progress;
          _commitUi(() {}, laser: true);
        }
      }
      if (_activeMode == RemoteControllerMode.driving) {
        _steering.setPedals(
          throttlePressed: _throttlePedalHeld,
          brakePressed: _brakePedalHeld,
        );
        _steering.advance(dtSeconds);
        final driving = _steering.state;
        final painted = _lastPaintedDrivingState;
        if (now - _lastDrivingPaintUs >= 33333 &&
            (painted == null ||
                driving.steering != painted.steering ||
                driving.throttle != painted.throttle ||
                driving.brake != painted.brake ||
                driving.paused != painted.paused)) {
          _lastDrivingPaintUs = now;
          _lastPaintedDrivingState = driving;
          _commitUi(() {}, driving: true);
        }
      }
      _lastDrivingTickUs = now;
      if (!_visionService.isDesktopOffloadPaused &&
          (_visionService.enableHardwareCameraStream ||
              _visionService.enableUltrasonicRanging ||
              _visionService.bodyDetectionEnabled ||
              _visionService.handDetectionEnabled)) {
        _visionService.tick();
        _sendVisionTelemetryMessageIfDue(now);
      }
      _sendState();
    });
  }

  /// One conditioned output for BLE and socket clients. The thumbstick remains
  /// visually tied to the finger; only transmitted intent follows the ramp.
  void _updateJoystick({double elapsed = 0, int? nowUs}) {
    if (_activeMode != RemoteControllerMode.joystick) return;
    _moveResponse.advance(elapsed);
    _lookResponse.advance(elapsed);
    final move = _moveResponse.output;
    final look = _lookResponse.output;
    final motion = _motionLook.sample(nowUs ?? _nowUs);
    if (_leftAutoWalkController.isAutoWalkLocked) {
      _stickX = 0.0;
      _stickY = math.max(move.y, 1.0);
      _moveAtEdge = true;
    } else {
      _stickX = move.x;
      _stickY = move.y;
    }
    // Right thumbstick horizontal deflection turns left/right according to
    // the active look mode; relative phone tilt while holding the look stick
    // contributes vertical pitch only.
    double x;
    double y;
    switch (_rightStickLookMode) {
      case VrRightStickLookMode.smoothDualAxis:
        x = _horizontalLookEnabled ? look.x : 0.0;
        y = look.y + motion.y;
      case VrRightStickLookMode.comfortSnapTurn:
        x = _horizontalLookEnabled
            ? _flickStickController.update(
                mode: _rightStickLookMode,
                x: _rawLookX,
                y: _rawLookY,
                dtSeconds: elapsed,
              )
            : 0.0;
        y = look.y + motion.y;
      case VrRightStickLookMode.flickStick:
        x = _horizontalLookEnabled
            ? _flickStickController.update(
                mode: _rightStickLookMode,
                x: _rawLookX,
                y: _rawLookY,
                dtSeconds: elapsed,
              )
            : 0.0;
        y = motion.y;
      case VrRightStickLookMode.inertialTrackball:
        if (_lookStickHeld) {
          x = _horizontalLookEnabled ? look.x : 0.0;
          y = look.y + motion.y;
        } else if (_inertialTrackballController.isCoasting) {
          final coast = _inertialTrackballController.advance(elapsed);
          x = _horizontalLookEnabled ? coast.x : 0.0;
          y = coast.y;
        } else {
          x = 0.0;
          y = 0.0;
        }
    }
    final magnitude = math.sqrt(x * x + y * y);
    if (magnitude > 1) {
      x /= magnitude;
      y /= magnitude;
    }
    _lookX = _rightLaser ? 0 : x;
    _lookY = _rightLaser ? 0 : y;
  }

  void _selectRightControl(bool laser) {
    if (_rightLaser == laser || _activeMode != RemoteControllerMode.joystick) {
      return;
    }
    _commitUi(() {
      _releaseInputs();
      _surfaceEpoch++;
      _rightLaser = laser;
    }, shell: true, controls: true);
    _hapticClick();
    _sendState(force: true);
  }

  void _setMotionCapability(VrMotionCapability capability) {
    if (!mounted || _motionCapability == capability) return;
    _commitUi(() {
      final wasDrivingWithMotion =
          _activeMode == RemoteControllerMode.driving &&
          _steering.motionAvailable;
      _motionCapability = capability;
      _steering.setMotionAvailable(capability == VrMotionCapability.available);
      if (capability == VrMotionCapability.unavailable) {
        _motionLook.reset();
        _angularVelocity.setZero();
        _lastGyroTime = null;
        if (wasDrivingWithMotion) {
          _steering.setPaused(true);
          _releaseInputs(send: true);
        }
      }
    }, settings: true, driving: true, controls: true);
  }

  void _selectMode(RemoteControllerMode mode) {
    _commitUi(() {
      _releaseInputs();
      _surfaceEpoch++;
      _activeMode = mode;
      _oneHandedLaserDetector.setModeActive(mode == RemoteControllerMode.laser);
      _laserSteadyDwell.reset();
      _wordsphereSearchSheetVisible = false;
      if (mode == RemoteControllerMode.laser) {
        _status = VrJoystickTranslationConstants.statusLaserOneHandReady;
      }
      _steering.setPaused(false);
      _steering.calibrate(_wheelOrientation);
      _lastDrivingTickUs = _nowUs;
    }, shell: true, connection: true, driving: true, laser: true, wordsphere: true);
    _syncImuSubscriptions();
    _hapticClick();
    _sendState(force: true);
  }

  void _centerSteering() {
    _commitUi(() => _steering.calibrate(_wheelOrientation), driving: true);
    _hapticClick();
    _sendState();
  }

  void _toggleDrivingPause() {
    final paused = !_steering.state.paused;
    _commitUi(() {
      _releaseInputs();
      _surfaceEpoch++;
      _steering.setPaused(paused);
    }, shell: true, driving: true, controls: true);
    if (paused) {
      _sendState();
    } else {
      _pulseDrivingAction();
    }
  }

  void _pulseDrivingAction({bool reset = false}) {
    _drivingActionTimer?.cancel();
    _commitUi(() {
      _btnAActive = !reset;
      _btnXActive = reset;
    }, controls: true);
    _sendState();
    _drivingActionTimer = Timer(const Duration(milliseconds: 150), () {
      if (!mounted) return;
      _commitUi(() {
        _btnAActive = false;
        _btnXActive = false;
      }, controls: true);
      _sendState();
    });
  }

  void _selectDrivingMenu() {
    _commitUi(() {
      _releaseInputs();
      // Drop old pedal gestures, including a pending tap-down, before making
      // the controller ready. Choosing a menu must never restore held throttle.
      _surfaceEpoch++;
      _steering.setPaused(false);
    }, shell: true, driving: true, controls: true);
    _pulseDrivingAction();
  }

  void _updateLaserSlide(double nx, double ny) {
    _commitUi(() {
      _laserSlideNormX = nx.clamp(-1.0, 1.0);
      _laserSlideNormY = ny.clamp(-1.0, 1.0);
      _laserStickX = _laserSlideNormX;
      _laserStickY = -_laserSlideNormY;

      // 180° frontal hemisphere: horizontal yaw clamped to [-pi/2, +pi/2] (-90° to +90°)
      _laserYaw = (_laserSlideNormX * (math.pi / 2)).clamp(
        -math.pi / 2,
        math.pi / 2,
      );
      // Vertical pitch clamped to [-1.25, 1.25] (~ -71° to +71°)
      _laserPitch = (-_laserSlideNormY * 1.25).clamp(-1.25, 1.25);

      // In VR coordinate system, positive elevation requires positive pitch around X,
      // and rightward heading requires negative yaw around Y.
      final qYaw = vm.Quaternion.axisAngle(vm.Vector3(0, 1, 0), -_laserYaw);
      final qPitch = vm.Quaternion.axisAngle(vm.Vector3(1, 0, 0), _laserPitch);
      _orientation = (qYaw * qPitch).normalized();
      _angularVelocity.setZero();
    }, laser: true, telemetry: true);
    _sendState();
  }

  void _pulseLaserClick() {
    if (!_laserInteractionReady) return;
    _laserClickPulseTimer?.cancel();
    _laserSteadyDwell.reset();
    _commitUi(() {
      _triggerActive = true;
      _btnAActive = true;
    }, laser: true, controls: true);
    _hapticMedium();
    _sendState(force: true);
    _laserClickPulseTimer = Timer(
      const Duration(
        milliseconds: VrJoystickConstants.laserClickPulseDurationMs,
      ),
      () {
        if (!mounted) return;
        _commitUi(() {
          _triggerActive = false;
          _btnAActive = false;
        }, laser: true, controls: true);
        _sendState(force: true);
      },
    );
  }

  void _nudgeLaserAimByPan(Offset delta) {
    if (_activeMode != RemoteControllerMode.laser) return;
    _laserSteadyDwell.reset();
    final nx = (_laserStickX + delta.dx / 180.0).clamp(-1.0, 1.0);
    final ny = (_laserStickY - delta.dy / 140.0).clamp(-1.0, 1.0);
    _updateLaserSlide(nx, -ny);
  }

  void _openWordsphereSearchSheet() {
    _laserSteadyDwell.reset();
    _commitUi(() {
      _wordsphereSearchSheetVisible = true;
    }, wordsphere: true, laser: true);
    _hapticMedium();
    _sendState(force: true);
  }

  void _closeWordsphereSearchSheet() {
    _commitUi(() {
      _wordsphereSearchSheetVisible = false;
    }, wordsphere: true, laser: true);
    _hapticLight();
    _sendState(force: true);
  }

  void _onWordsphereQueryChanged(String query) {
    final trimmed = query.trim();
    _commitUi(() {
      _activeSearchQuery = trimmed.isEmpty
          ? null
          : trimmed.substring(
              0,
              math.min(
                trimmed.length,
                VrJoystickConstants.maxSearchQueryLength,
              ),
            );
    }, wordsphere: true, laser: true);
    _sendState(force: true);
  }

  void _submitWordsphereSearch(String rawQuery) {
    final trimmed = rawQuery.trim();
    if (trimmed.isEmpty) {
      _closeWordsphereSearchSheet();
      return;
    }
    final normalized = trimmed.substring(
      0,
      math.min(trimmed.length, VrJoystickConstants.maxSearchQueryLength),
    );
    _searchSubmitPulseTimer?.cancel();
    _commitUi(() {
      _activeSearchQuery = normalized;
      _searchSubmittedPulse = true;
      _wordsphereSearchSheetVisible = false;
    }, wordsphere: true, laser: true);
    _hapticDoublePulse();
    _sendState(force: true);
    _searchSubmitPulseTimer = Timer(
      const Duration(
        milliseconds: VrJoystickConstants.laserClickPulseDurationMs,
      ),
      () {
        if (!mounted) return;
        _commitUi(() {
          _searchSubmittedPulse = false;
        }, wordsphere: true, laser: true);
        _sendState(force: true);
      },
    );
  }

  String get _transportLabel {
    if (_usesExternalLink) {
      return _externalConnectionLabel;
    }
    if (!widget.allowWifiConnection) {
      return VrJoystickTranslationConstants.transportBluetoothLe;
    }
    if (_lastTarget != null) {
      return VrJoystickTranslationConstants.transportDirectSocket;
    }
    switch (widget.transportType) {
      case VrTransportType.bluetoothLe:
        return _useWifiOverride
            ? VrJoystickTranslationConstants.transportDirectSocket
            : VrJoystickTranslationConstants.transportBluetoothLePending;
      case VrTransportType.wifiDirect:
        return VrJoystickTranslationConstants.transportWifiDirectPending;
      case VrTransportType.localSocket:
        return VrJoystickTranslationConstants.transportDirectSocket;
    }
  }

  String get _externalConnectionLabel =>
      widget.connectionLabel?.trim().isNotEmpty == true
      ? widget.connectionLabel!.trim()
      : _isDockWifiExternalLink
      ? VrJoystickTranslationConstants.transportDockWifi
      : widget.transportType == VrTransportType.bluetoothLe ||
            !widget.allowWifiConnection
      ? VrJoystickTranslationConstants.transportBluetoothLe
      : VrJoystickTranslationConstants.transportExternalLink;

  static const _bluetoothPairingNotice =
      VrJoystickTranslationConstants.statusBluetoothPairingNotice;

  bool get _usesExternalLink =>
      widget.linkConnector != null &&
      (!widget.allowWifiConnection || !_useWifiOverride);

  bool get _isDockWifiExternalLink =>
      _usesExternalLink && widget.externalLinkOverWifi;

  bool get _showsBluetooth =>
      (!widget.allowWifiConnection || _usesExternalLink) &&
      !_isDockWifiExternalLink;

  String get _primaryConnectButtonLabel {
    if (_isDockWifiExternalLink) {
      return _isConnected
          ? VrJoystickTranslationConstants.statusDockWifiConnectedShort
          : VrJoystickTranslationConstants.buttonConnectDock;
    }
    return _isConnected
        ? VrJoystickTranslationConstants.buttonReconnect
        : VrJoystickTranslationConstants.buttonConnect;
  }

  bool get _hasConnectionTarget =>
      _usesExternalLink || widget.allowWifiConnection;

  String get _targetDescription => (_showsBluetooth || _isDockWifiExternalLink)
      ? _externalConnectionLabel
      : '${_lastTarget?.host ?? widget.targetHost ?? _discoveredHost ?? VrJoystickTranslationConstants.statusUnpairedLabel}${VrJoystickConstants.colonSeparator}$_targetPort${VrJoystickConstants.spaceOpenParen}$_transportLabel${VrJoystickConstants.closeParen}';

  static Future<void> _closeLink(VrControllerLink link) async {
    try {
      await link.close();
    } catch (_) {
      // A failed transport teardown must not interfere with another session.
    }
  }

  bool get _canReconnect =>
      mounted &&
      _surfaceMounted &&
      _isForeground &&
      _reconnectEnabled &&
      !_isConnected &&
      !_isConnecting;

  void _scheduleReconnect({bool immediately = false}) {
    if (!_canReconnect || _reconnectTimer != null) return;
    // A visor can stay asleep/out of range longer than the initial backoff.
    // Keep trying at the capped interval while this controller is foreground;
    // explicit rejection, editing the target or leaving still cancels recovery.
    final delay = immediately
        ? Duration.zero
        : _reconnectDelays[_reconnectAttempt];
    if (!immediately && _reconnectAttempt < _reconnectDelays.length - 1) {
      _reconnectAttempt++;
    }
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      if (_canReconnect) unawaited(_connect(automatic: true));
    });
  }

  void _stopAutomaticReconnect() {
    _reconnectEnabled = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  void _editConnectionTarget() {
    _stopAutomaticReconnect();
    if (_isConnecting) {
      _cancelPendingConnection();
      _isConnecting = false;
    }
  }

  static bool _isSessionExpired(Object error) =>
      (error is VrControllerConnectionException && error.isSessionExpired) ||
      (error is WebSocketException &&
          (error.httpStatusCode == HttpStatus.unauthorized ||
              error.httpStatusCode == HttpStatus.forbidden));

  static bool _canRetryConnection(Object error) {
    if (_isSessionExpired(error)) return false;
    if (error is VrControllerConnectionException) return error.canRetry;
    if (error is TimeoutException ||
        error is SocketException ||
        error is HttpException ||
        error is HandshakeException) {
      return true;
    }
    if (error is WebSocketException) {
      final status = error.httpStatusCode;
      return status == null ||
          status == HttpStatus.requestTimeout ||
          status == HttpStatus.tooManyRequests ||
          status >= 500;
    }
    // Unknown provider failures may be permission/configuration errors. The
    // provider must classify them before we repeat a platform prompt.
    return false;
  }

  Future<void> _connect({bool automatic = false}) async {
    if (!mounted || !_surfaceMounted || !_isForeground || _isConnecting) {
      return;
    }
    if (automatic && !_canReconnect) return;
    if (!_hasConnectionTarget) {
      _stopAutomaticReconnect();
      _commitUi(() => _status = _bluetoothPairingNotice, connection: true);
      return;
    }
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    VrControllerConnectionTarget? target;
    try {
      if (!_usesExternalLink) {
        target = VrControllerConnectionTarget.parse(
          _ipController.text,
          pairedHost: _lastTarget?.host ?? widget.targetHost,
          pairedPort: _lastTarget?.port ?? _targetPort,
          sessionToken: _lastTarget?.token ?? widget.sessionToken,
          transportType: _lastTarget == null
              ? (_useWifiOverride
                    ? VrTransportType.localSocket
                    : widget.transportType)
              : VrTransportType.localSocket,
        );
      }
    } on FormatException catch (error) {
      _stopAutomaticReconnect();
      _commitUi(() => _status = error.message, connection: true);
      return;
    } on UnsupportedError catch (error) {
      _stopAutomaticReconnect();
      _commitUi(
        () => _status =
            error.message ?? VrJoystickTranslationConstants.transportPending, connection: true);
      return;
    }
    if (!automatic) _reconnectAttempt = 0;
    _reconnectEnabled = true;
    final generation = ++_connectionGeneration;
    _clearCast();
    _releaseInputs(send: true);
    final previous = _socket;
    _socket = null;
    _linkSubscription?.cancel();
    _linkSubscription = null;
    if (previous != null) unawaited(_closeLink(previous));
    _commitUi(() {
      _isConnecting = true;
      _isConnected = false;
      _status = target == null
          ? '${VrJoystickTranslationConstants.statusConnectingPrefix}$_externalConnectionLabel${VrJoystickTranslationConstants.statusEllipsis}'
          : '${VrJoystickTranslationConstants.statusConnectingToVisorPrefix}${target.host}${VrJoystickConstants.colonSeparator}${target.port}${VrJoystickTranslationConstants.statusEllipsis}';
    }, connection: true);

    try {
      final socket = await _openLink(target?.webSocketUri, generation);
      if (!mounted || generation != _connectionGeneration) {
        unawaited(_closeLink(socket));
        return;
      }
      _socket = socket;
      _lastVisionTelemetryUs = 0;
      _lastMiniFrameVisionUs = 0;
      _lastFrontHandCaptureUs = null;
      _socketTarget = target;
      _socketGeneration = generation;
      _attachLinkQuality(socket);
      _hostModeSession.reset();
      _visionService.noteVisorClock(null);
      _effectivePassthroughRevision = -1;
      _desktopBridgeRevision = -1;
      _desktopBridge = null;
      unawaited(_visionService.setDesktopOffloadPaused(false));
      _hasEffectivePassthroughState = false;
      _pendingPassthroughMix = null;
      _lastHostMode = null;
      _hostActions = const {};
      _reconnectAttempt = 0;
      if (target != null) {
        _lastTarget = target;
        _targetPort = target.port;
      }
      _sequence = 0;
      _statePacer.reset();
      _releaseInputs();
      _surfaceEpoch++;
      if (_activeMode == RemoteControllerMode.driving) {
        _steering.setPaused(true);
      }
      _commitUi(
        () {
          _isConnected = true;
          _isConnecting = false;
          _status = target == null
              ? '${VrJoystickTranslationConstants.statusLinkedExternalPrefix}$_externalConnectionLabel'
              : widget.isChildRole
              ? '${VrJoystickTranslationConstants.statusLinkedParentVisorPrefix}${target.host}${VrJoystickConstants.colonSeparator}${target.port}${VrJoystickConstants.closeParen}'
              : VrJoystickTranslationConstants.statusConnectedToVisor;
        },
        shell: true,
        connection: true,
        driving: true,
        controls: true,
      );
      _notifyPassthroughSettings();
      if (target != null) unawaited(_rememberHost(target.host));
      _hapticDoublePulse();
      _linkSubscription = socket.messages.listen(
        (data) => _onHostMessage(data, socket, generation),
        onDone: () => _onDisconnected(socket),
        onError: (Object error) => _onDisconnected(socket, error: error),
        cancelOnError: true,
      );
      _sendState();
      _sendPublicTrackingMarker();
      unawaited(_announceAiCapabilities(socket, generation));
      if (_joystickHandsRequested && _isForeground) {
        unawaited(_visionService.autoStartHandsIfPermitted());
      }
      // The callback is observational; a host storage failure must not tear
      // down the authenticated controller transport.
      if (_isConnected && identical(_socket, socket)) {
        _notifySessionCallback(() => widget.onConnected?.call(target));
      }
    } catch (e) {
      if (mounted && generation == _connectionGeneration) {
        _connectionGeneration++;
        final failedLink = _socket;
        _socket = null;
        _linkSubscription?.cancel();
        _linkSubscription = null;
        if (failedLink != null) unawaited(_closeLink(failedLink));
        final expired = _isSessionExpired(e);
        if (!_canRetryConnection(e)) _stopAutomaticReconnect();
        _commitUi(() {
          _isConnected = false;
          _isConnecting = false;
          // Exceptions can contain the authenticated URL; don't echo secrets.
          _status = expired
              ? VrJoystickTranslationConstants.statusLinkExpired
              : _isDockWifiExternalLink
              ? '${VrJoystickTranslationConstants.statusExternalConnectFailedPrefix}$_externalConnectionLabel${VrJoystickTranslationConstants.statusDockConnectFailedSuffix}'
              : _usesExternalLink
              ? '${VrJoystickTranslationConstants.statusExternalConnectFailedPrefix}$_externalConnectionLabel${VrJoystickTranslationConstants.statusExternalConnectFailedSuffix}'
              : VrJoystickTranslationConstants.statusWifiConnectFailed;
        }, connection: true);
        if (expired) {
          _notifySessionCallback(() => widget.onSessionExpired?.call(target));
        }
        _scheduleReconnect();
      }
    }
  }

  void _notifySessionCallback(VoidCallback? callback) {
    try {
      callback?.call();
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          context: ErrorDescription(
            VrJoystickTranslationConstants.errorWhileUpdatingSavedSession,
          ),
        ),
      );
    }
  }

  void _attachLinkQuality(VrControllerLink socket) {
    _detachLinkQuality(notify: false);
    if (socket is VrObservableControllerLink) {
      _observableLink = socket;
      _linkQuality = socket.linkQualityListenable.value;
      socket.linkQualityListenable.addListener(_onLinkQualityChanged);
      _applyLinkQuality(_linkQuality);
    }
  }

  void _detachLinkQuality({bool notify = true}) {
    final prev = _observableLink;
    if (prev != null) {
      prev.linkQualityListenable.removeListener(_onLinkQualityChanged);
    }
    _observableLink = null;
    _linkQuality = null;
    _restartStreamTimer(16);
    if (notify && mounted) _commitUi(() {}, connection: true);
  }

  void _onLinkQualityChanged() {
    final current = _observableLink?.linkQualityListenable.value;
    if (!mounted || current == _linkQuality) return;
    _commitUi(() {
      _linkQuality = current;
    }, connection: true);
    _applyLinkQuality(current);
  }

  void _applyLinkQuality(VrControllerLinkQuality? quality) {
    final bridgeHz = (_desktopBridge?.stationConnected ?? false)
        ? _desktopBridge!.recommendedJoystickHz
        : 60;
    final effectiveHz = quality != null
        ? math.max(quality.recommendedHz, !_showsBluetooth ? bridgeHz : 60)
        : (!_showsBluetooth ? bridgeHz : 60);
    final targetMs = effectiveHz >= 120 ? 8 : 16;
    _restartStreamTimer(targetMs);
    final offloadedToDesktop = _desktopBridge?.castOffloadedToDesktop ?? false;
    if (offloadedToDesktop || (quality != null && !quality.canCarryVideoCast)) {
      if (_castPreview.value != null) _castPreview.value = null;
    } else if (_isForeground &&
        _castAutoEnabled &&
        !_deviceIsLowRam &&
        _castOffer != null &&
        _castPreview.value == null) {
      _castPreview.value = _castOffer;
    }
  }

  void _clearCast({bool forgetOffer = true}) {
    _castGeneration++;
    if (forgetOffer) {
      _castOffer = null;
      _castAutoEnabled = !_deviceIsLowRam;
    }
    _castPreview.value = null;
  }

  bool get _canDisplayCastUi => _linkQuality?.canCarryVideoCast ?? true;

  bool _acceptCastOffer(Object? data) {
    if (data is! String || data.length > 2048) return false;
    Object? message;
    try {
      message = jsonDecode(data);
    } catch (_) {
      return false;
    }
    if (message is! Map<String, dynamic> ||
        message[VrJoystickConstants.fieldType] !=
            VrJoystickConstants.castPreviewMessageType) {
      return false;
    }
    if (!message.containsKey(VrJoystickConstants.fieldUrl)) return true;
    final raw = message[VrJoystickConstants.fieldUrl];
    if (raw != null && raw is! String) return true;
    final uri = raw is String ? VrCastSession.tryParse(raw)?.viewerUri : null;
    if (raw != null && uri == null) return true;
    if (uri != _castOffer) {
      _clearCast();
      _castOffer = uri;
      if (_isForeground &&
          _castAutoEnabled &&
          _canDisplayCastUi &&
          !(_desktopBridge?.castOffloadedToDesktop ?? false)) {
        _castPreview.value = uri;
      }
      if (mounted) _commitUi(() {}, connection: true);
    }
    return true;
  }

  bool _acceptEffectivePassthroughState(Object? data) {
    if (data is! String || data.length > 1023) return false;
    Object? decoded;
    try {
      decoded = jsonDecode(data);
    } catch (_) {
      return false;
    }
    if (decoded is! Map<String, dynamic> ||
        decoded[VrJoystickConstants.fieldType] !=
            VrJoystickConstants.passthroughStateMessageType) {
      return false;
    }
    final revision = decoded[VrJoystickConstants.fieldRevision];
    final mix = decoded[VrJoystickConstants.fieldPassthroughMix];
    final enabled = decoded['cameraEnabled'];
    if (revision is! int ||
        revision < 0 ||
        revision > 0x7fffffff ||
        revision <= _effectivePassthroughRevision ||
        mix is! num ||
        !mix.isFinite ||
        mix < 0 ||
        mix > 1 ||
        enabled is! bool) {
      return true;
    }
    _effectivePassthroughRevision = revision;
    final effective = enabled ? mix.toDouble() : 0.0;
    _commitUi(() {
      _hasEffectivePassthroughState = true;
      _reportedPassthroughMix = effective;
      if (_pendingPassthroughMix case final pending?) {
        if ((pending - effective).abs() < .005) _pendingPassthroughMix = null;
      }
      if (_pendingPassthroughMix == null) {
        _passthroughGesture.setPassthroughMix(effective);
      }
      _lastSentPassthroughMix = _passthroughGesture.passthroughMix;
      _lastPassthroughHapticBucket = (_passthroughGesture.passthroughMix * 4)
          .round();
    }, passthrough: true, connection: true);
    _notifyPassthroughSettings();
    // Do not echo this observation as an input, command, ACK or haptic. Only
    // an explicit local slider/tap/gesture may request a camera change.
    return true;
  }

  Future<void> _openCast() async {
    if (!mounted || _castDialogOpen) return;
    final generation = _castGeneration;
    final input = TextEditingController();
    String? validation;
    Uri? selected;
    _commitUi(() {
      _castDialogOpen = true;
      _releaseInputs(send: true);
      _surfaceEpoch++;
    }, shell: true, settings: true, controls: true);
    try {
      selected = await showDialog<Uri>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => AlertDialog(
            title: const Text(VrJoystickTranslationConstants.castWifiTitle),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      VrJoystickTranslationConstants.castWifiDescription,
                    ),
                    if (_castOffer != null) ...[
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        key: const ValueKey(
                          VrJoystickConstants.keyCastUseOffer,
                        ),
                        onPressed: () => Sint.pop(_castOffer),
                        icon: const Icon(Icons.cast_connected),
                        label: const Text(
                          VrJoystickTranslationConstants.castViewLinkedVisor,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey(VrJoystickConstants.keyCastManualUri),
                      controller: input,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText:
                            VrJoystickTranslationConstants.castPasteLinkLabel,
                        errorText: validation,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      VrJoystickTranslationConstants.castLowFpsNotice,
                      style: TextStyle(color: Colors.white60, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Sint.pop(),
                child: const Text(VrJoystickTranslationConstants.castCancel),
              ),
              TextButton(
                onPressed: () {
                  final session = VrCastSession.tryParse(input.text);
                  if (session == null) {
                    update(
                      () => validation =
                          VrJoystickTranslationConstants.castPasteFullLocalLink,
                    );
                    return;
                  }
                  Sint.pop(session.viewerUri);
                },
                child: const Text(VrJoystickTranslationConstants.castViewLink),
              ),
            ],
          ),
        ),
      );
    } finally {
      // Dialog transitions can still use its controller for one frame.
      WidgetsBinding.instance.addPostFrameCallback((_) => input.dispose());
      if (mounted) _commitUi(() => _castDialogOpen = false, settings: true, laser: true);
    }
    if (!mounted ||
        !_isForeground ||
        generation != _castGeneration ||
        selected == null) {
      return;
    }
    _castAutoEnabled = true;
    _castPreview.value = selected;
  }

  Future<void> _projectCast(Uri uri) async {
    if (_castDialogOpen || !mounted) return;
    _commitUi(() {
      _castDialogOpen = true;
      _releaseInputs(send: true);
      _surfaceEpoch++;
    }, shell: true, settings: true, controls: true);
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text(VrJoystickTranslationConstants.castProjectTitle),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    VrJoystickTranslationConstants.castProjectDescription,
                  ),
                  const SizedBox(height: 12),
                  QrImageView(
                    data: uri.toString(),
                    size: 168,
                    backgroundColor: Colors.white,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    VrJoystickTranslationConstants.castProjectHdmiHint,
                    style: TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: uri.toString()));
              },
              icon: const Icon(Icons.copy),
              label: const Text(VrJoystickTranslationConstants.castCopyLink),
            ),
            TextButton(
              onPressed: () => Sint.pop(),
              child: const Text(
                VrJoystickTranslationConstants.castBackToController,
              ),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) _commitUi(() => _castDialogOpen = false, settings: true, laser: true);
    }
  }

  bool _acceptDesktopBridgeState(Object? data) {
    final bridge = VrDesktopBridgeState.tryParseMessage(data);
    if (bridge == null) return false;
    if (bridge.revision <= _desktopBridgeRevision) return true;
    _desktopBridgeRevision = bridge.revision;
    final activeBridge = bridge.stationConnected ? bridge : null;
    if (activeBridge != null && activeBridge.castOffloadedToDesktop) {
      _castPreview.value = null;
    } else if (activeBridge == null &&
        _isForeground &&
        _castAutoEnabled &&
        !_deviceIsLowRam &&
        _canDisplayCastUi &&
        _castOffer != null) {
      _castPreview.value = _castOffer;
    }
    unawaited(
      _visionService.setDesktopOffloadPaused(
        activeBridge != null && activeBridge.visionOffloadedToDesktop,
      ),
    );
    _commitUi(() {
      _desktopBridge = activeBridge;
    }, connection: true);
    _applyLinkQuality(_linkQuality);
    if (activeBridge?.hapticAlert == 'desk_proximity_warning') {
      _hapticDoublePulse();
    } else if (activeBridge?.hapticAlert == 'hand_pinch_confirm') {
      _hapticClick();
    }
    return true;
  }

  void _onHostMessage(Object? data, VrControllerLink socket, int generation) {
    if (!mounted ||
        !_surfaceMounted ||
        generation != _socketGeneration ||
        !identical(_socket, socket)) {
      return;
    }
    if (_acceptEffectivePassthroughState(data) ||
        _acceptDesktopBridgeState(data) ||
        _acceptCastOffer(data) ||
        _acceptHapticPulse(data) ||
        _acceptAiInferRequest(data, socket, generation)) {
      return;
    }
    final hadHostRequest = _hostModeSession.revision != null;
    final previousHostMode = _lastHostMode;
    final request = _hostModeSession.accept(
      data,
      onClock: _visionService.noteVisorClock,
    );
    if (request == null) return;
    _lastHostMode = request.mode;
    if (hadHostRequest &&
        previousHostMode == request.mode &&
        request.mode == _activeMode &&
        request.horizontalLook == _horizontalLookEnabled) {
      // An acknowledged host mode gets captions without dropping held inputs.
      _commitUi(() => _hostActions = request.actions, controls: true);
      _sendState(force: true);
      return;
    }
    final preservePause = request.mode == _activeMode && _steering.state.paused;
    // Mode requests are scoped to this authenticated socket. Send no packet
    // between accepting its revision and installing a completely neutral mode.
    _commitUi(() {
      _hostActions = request.actions;
      _releaseInputs();
      _surfaceEpoch++;
      _activeMode = request.mode;
      _horizontalLookEnabled = request.horizontalLook;
      // A genuinely new experience opens ready, with all controls released.
      // A fresh socket or manually matching layout still needs a neutral ACK.
      // Matching layouts preserve a prior pause, including after reconnect.
      _steering.setPaused(
        request.mode == RemoteControllerMode.driving &&
            (!_isForeground || preservePause),
      );
      _lastDrivingTickUs = _nowUs;
      _status = request.mode == RemoteControllerMode.driving
          ? VrJoystickTranslationConstants.statusDrivingReady
          : request.mode == RemoteControllerMode.nes
          ? VrJoystickTranslationConstants.statusNesReady
          : VrJoystickTranslationConstants.statusJoystickReady;
    }, shell: true, connection: true, controls: true, driving: true, settings: true);
    _syncImuSubscriptions();
    // Even while backgrounded the host must receive a neutral mode ACK.
    _sendState(force: true);
  }

  Future<VrControllerLink> _openLink(Uri? uri, int generation) {
    final completion = Completer<VrControllerLink>();
    _pendingConnection = completion;
    _connectionTimeout = Timer(widget.connectionTimeout, () {
      if (!completion.isCompleted) {
        _pendingConnection = null;
        _connectionTimeout = null;
        completion.completeError(
          TimeoutException(
            VrJoystickTranslationConstants.errorConnectionTimedOut,
          ),
        );
      }
    });
    unawaited(
      Future<VrControllerLink>.sync(() {
        final connector = _usesExternalLink ? widget.linkConnector : null;
        if (connector != null) return connector();
        if (!widget.allowWifiConnection) {
          throw UnsupportedError(_bluetoothPairingNotice);
        }
        return WebSocket.connect(
          uri!.toString(),
        ).then(VrWebSocketControllerLink.new);
      }).then<void>(
        (socket) {
          // Dart cannot cancel the underlying upgrade: close any late arrival.
          if (!mounted ||
              generation != _connectionGeneration ||
              completion.isCompleted) {
            unawaited(_closeLink(socket));
            return;
          }
          _connectionTimeout?.cancel();
          _connectionTimeout = null;
          _pendingConnection = null;
          if (!socket.isOpen) {
            unawaited(_closeLink(socket));
            completion.completeError(
              const VrControllerConnectionException(
                VrJoystickTranslationConstants.errorControllerLinkClosed,
              ),
            );
            return;
          }
          completion.complete(socket);
        },
        onError: (Object error, StackTrace stack) {
          if (completion.isCompleted) return;
          _connectionTimeout?.cancel();
          _connectionTimeout = null;
          _pendingConnection = null;
          completion.completeError(error, stack);
        },
      ),
    );
    return completion.future;
  }

  void _cancelPendingConnection() {
    _connectionGeneration++;
    _connectionTimeout?.cancel();
    _connectionTimeout = null;
    final completion = _pendingConnection;
    _pendingConnection = null;
    if (completion != null && !completion.isCompleted) {
      completion.completeError(
        StateError(VrJoystickTranslationConstants.errorConnectionCancelled),
      );
    }
  }

  Future<void> _rememberHost(String host) async {
    if (!widget.allowWifiConnection) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!widget.allowWifiConnection) return;
      await prefs.setString(VrJoystickConstants.prefKeyHostIp, host);
    } catch (_) {}
  }

  void _onDisconnected(VrControllerLink socket, {Object? error}) {
    if (!mounted || !_surfaceMounted || !identical(_socket, socket)) return;
    _connectionHapticTimer?.cancel();
    _connectionHapticTimer = null;
    final target = _socketTarget;
    final expired = error != null && _isSessionExpired(error);
    final permanent =
        (error is VrControllerConnectionException && !error.canRetry) ||
        (socket is VrWebSocketControllerLink &&
            socket.socket.closeCode == WebSocketStatus.policyViolation);
    if (expired || permanent) _stopAutomaticReconnect();
    _socket = null;
    _socketTarget = null;
    _detachLinkQuality(notify: false);
    _linkSubscription?.cancel();
    _linkSubscription = null;
    unawaited(_closeLink(socket));
    _socketGeneration = 0;
    _hostModeSession.reset();
    _visionService.noteVisorClock(null);
    _lastHostMode = null;
    _hostActions = const {};
    _desktopBridge = null;
    _desktopBridgeRevision = -1;
    if (_joystickHandsRequested && !_visionService.bodyDetectionEnabled) {
      unawaited(_visionService.stop());
    }
    unawaited(_visionService.setDesktopOffloadPaused(false));
    _clearCast();
    _statePacer.reset();
    if (_activeMode == RemoteControllerMode.driving) {
      _steering.setPaused(true);
    }
    _releaseInputs();
    _commitUi(() {
      _surfaceEpoch++;
      _isConnected = false;
      _hasEffectivePassthroughState = false;
      _pendingPassthroughMix = null;
      _isConnecting = false;
      _status = expired
          ? VrJoystickTranslationConstants.statusLinkExpired
          : !_reconnectEnabled
          ? VrJoystickTranslationConstants.statusDisconnectedManual
          : VrJoystickTranslationConstants.statusDisconnectedReconnecting;
    }, shell: true, connection: true, passthrough: true, controls: true);
    _notifyPassthroughSettings();
    if (expired) {
      _notifySessionCallback(() => widget.onSessionExpired?.call(target));
    }
    _scheduleReconnect();
  }

  void _clearTouchIntentState() {
    for (final timer in _buttonDeferTimers.values) {
      timer.cancel();
    }
    _buttonDeferTimers.clear();
    _buttonDownGlobalPositions.clear();
    _stickHaloActiveWings.clear();
    _touchIntentArbiter.clear();
  }

  void _releaseInputs({bool send = false}) {
    _clearTouchIntentState();
    _moveResponse.reset();
    _lookResponse.reset();
    _motionLook.reset();
    _lookStickHeld = false;
    _lastDrivingTickUs = _nowUs;
    _drivingActionTimer?.cancel();
    _drivingActionTimer = null;
    _laserClickPulseTimer?.cancel();
    _laserClickPulseTimer = null;
    _searchSubmitPulseTimer?.cancel();
    _searchSubmitPulseTimer = null;
    _recenterResetTimer?.cancel();
    _recenterResetTimer = null;
    _stickClickPulseTimer?.cancel();
    _stickClickPulseTimer = null;
    _leftAutoWalkController.reset();
    _rightStickClickDetector.reset();
    _flickStickController.reset();
    _inertialTrackballController.reset();
    _rawLookX = 0;
    _rawLookY = 0;
    _stickX = 0;
    _stickY = 0;
    _dpadX = 0;
    _dpadY = 0;
    _moveAtEdge = false;
    _lookX = 0;
    _lookY = 0;
    _laserStickX = 0;
    _laserStickY = 0;
    _isLaserSlideActive = false;
    _laserSlidePointer = null;
    _laserSlideNormX = 0;
    _laserSlideNormY = 0;
    _recenterTriggered = false;
    _triggerActive = false;
    _actionActive = false;
    _btnAActive = false;
    _btnBActive = false;
    _btnXActive = false;
    _btnYActive = false;
    _btnLActive = false;
    _btnRActive = false;
    _btnZLActive = false;
    _turboLocked = false;
    _btnZRActive = false;
    _btnGripActive = false;
    _stickClickActive = false;
    _searchSubmittedPulse = false;
    _passthroughGesture.cancelGesture();
    _exclusiveControlPointers.clear();
    _throttlePedalHeld = false;
    _brakePedalHeld = false;
    _gripHoldTimer?.cancel();
    _gripHoldTimer = null;
    _angularVelocity.setZero();
    _lastGyroTime = null;
    _steering.release();
    if (send) _sendState(force: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _shakeDetector.reset();
    _oneHandedLaserDetector.posture.reset();
    _isForeground = state == AppLifecycleState.resumed;
    _syncImuSubscriptions();
    if (!_isForeground) {
      _clearCast(forgetOffer: false);
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
      _cancelPendingConnection();
      _commitUi(() {
        if (_activeMode == RemoteControllerMode.driving) {
          _steering.setPaused(true);
        }
        _releaseInputs(send: true);
        // Discard held thumbstick/pad gestures across suspension as well.
        _surfaceEpoch++;
        _isConnecting = false;
      }, shell: true, connection: true, driving: true, controls: true);
    } else {
      _lastGyroTime = null;
      if (_castAutoEnabled &&
          _canDisplayCastUi &&
          !(_desktopBridge?.castOffloadedToDesktop ?? false)) {
        _castPreview.value = _castOffer;
      }
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      final socket = _socket;
      if (socket != null && !socket.isOpen) _onDisconnected(socket);
      _reconnectAttempt = 0;
      // A surviving link receives neutral state immediately. A suspended or
      // lost link gets one fresh retry cycle using the same in-memory pairing.
      _sendState(force: true);
      _scheduleReconnect(immediately: true);
    }
  }

  void _notifyPassthroughSettings() {
    if (mounted && _surfaceMounted) {
      _passthroughSettingsRevision.value++;
    }
  }

  bool get _canControlPassthrough =>
      _isConnected &&
      (_socket?.isOpen ?? false) &&
      _hasEffectivePassthroughState;

  String get _passthroughStatus => !_isConnected
      ? 'Sin conexión · reconectar'
      : !_hasEffectivePassthroughState
      ? 'Sincronizando visor'
      : _pendingPassthroughMix != null
      ? 'Esperando visor'
      : '${(_reportedPassthroughMix * 100).round()}${VrJoystickTranslationConstants.passthroughPercentSuffix}';

  void _setBreakthroughMix(double mix) {
    if (!mix.isFinite || !_canControlPassthrough) return;
    final clamped = mix.clamp(0.0, 1.0);
    _commitUi(() {
      _passthroughGesture.setPassthroughMix(clamped);
    }, passthrough: true, connection: true);
    final bucket = (clamped * 4).round();
    if (bucket != _lastPassthroughHapticBucket) {
      _lastPassthroughHapticBucket = bucket;
      _hapticClick();
    }
    _sendPassthroughControlMessage(force: true, userCommand: true);
    _sendState();
  }

  Widget _exclusivePassthroughControl(Widget child) => Listener(
    onPointerDown: (event) => _exclusiveControlPointers.add(event.pointer),
    child: child,
  );

  void _toggleBreakthroughMix() {
    if (!_canControlPassthrough) return;
    final current = _passthroughGesture.passthroughMix;
    final next = current < 0.25 ? 0.65 : (current < 0.85 ? 1.0 : 0.0);
    _commitUi(() {
      _passthroughGesture.setPassthroughMix(next);
    }, passthrough: true, connection: true);
    _hapticMedium();
    _sendPassthroughControlMessage(force: true, userCommand: true);
    _sendState(force: true);
  }

  void _toggleSpatialHud([bool? value]) {
    if (!_canControlPassthrough) return;
    final next = value ?? !_spatialHudVisible;
    _commitUi(() {
      _spatialHudVisible = next;
    }, connection: true, settings: true);
    _hapticClick();
    _sendPassthroughControlMessage(force: true);
    _sendState(force: true);
  }

  Future<void> _toggleJoystickHands() async {
    _hapticClick();
    _joystickHandsRequested = !_visionService.handDetectionEnabled;
    if (_joystickHandsRequested) {
      await _visionService.enableHandsSensing(preferFrontCamera: true);
    } else {
      await _visionService.disableHandsSensing();
    }
    if (mounted) _commitUi(() {}, connection: true);
  }

  void _sendPassthroughControlMessage({
    bool force = false,
    bool userCommand = false,
  }) {
    final ws = _socket;
    if (ws == null || !ws.isOpen || !_isConnected) return;
    final mix = _passthroughGesture.passthroughMix;
    if (userCommand) {
      if (!_canControlPassthrough) return;
      _pendingPassthroughMix = (mix - _reportedPassthroughMix).abs() > .005
          ? mix
          : null;
      _notifyPassthroughSettings();
    }
    if (!force &&
        (mix - _lastSentPassthroughMix).abs() < 0.015 &&
        _spatialHudVisible == _lastSentSpatialHudVisible) {
      return;
    }
    _lastSentPassthroughMix = mix;
    _lastSentSpatialHudVisible = _spatialHudVisible;
    final controlPayload = jsonEncode({
      VrJoystickConstants.fieldType: VrJoystickConstants.passthroughControlType,
      if (userCommand) VrJoystickConstants.fieldPassthroughCommand: true,
      VrJoystickConstants.fieldPassthroughMix: mix,
      VrJoystickConstants.fieldPassthroughActive:
          _passthroughGesture.passthroughActive,
      VrJoystickConstants.fieldSpatialHudVisible: _spatialHudVisible,
    });
    try {
      ws.add(controlPayload);
    } catch (_) {
      _onDisconnected(ws);
    }
  }

  void _sendMusicToggleCommand() {
    _hapticClick();
    final ws = _socket;
    if (ws == null || !ws.isOpen || !_isConnected) return;
    final payload = jsonEncode({
      VrJoystickConstants.fieldType: VrJoystickConstants.musicControlType,
      VrJoystickConstants.fieldMusicAction:
          VrJoystickConstants.musicActionToggle,
    });
    try {
      ws.add(payload);
    } catch (_) {
      _onDisconnected(ws);
    }
  }

  void _sendGesturePassthroughChange(double previousMix) {
    if ((_passthroughGesture.passthroughMix - previousMix).abs() > 0.000001) {
      _sendPassthroughControlMessage(force: true, userCommand: true);
    }
  }

  void _onVisionServiceUpdated() {
    if (!mounted || !_isForeground || !_isConnected) return;
    _sendVisionTelemetryMessageIfDue(_nowUs);
  }

  void _sendVisionTelemetryMessageIfDue(int nowUs) {
    final ws = _socket;
    if (ws == null || !ws.isOpen || !_isConnected || !_isForeground) return;
    final frontHands = _visionService.isFrontHandStream;
    final fastHands =
        _visionService.handDetectionEnabled ||
        _visionService.hasFreshMlHandSample;
    final fastLink =
        fastHands &&
            _showsBluetooth &&
            ws is VrFastVisionLink &&
            (ws as VrFastVisionLink).supportsFastVision
        ? ws as VrFastVisionLink
        : null;
    const bleHandsUs = 420000;
    // A front-camera recognition already has its own adaptive budget. On
    // Wi-Fi send it at completion instead of waiting for another stick tick.
    final minIntervalUs = frontHands && !_showsBluetooth
        ? 0
        : fastHands
        ? (_showsBluetooth && fastLink == null ? bleHandsUs : 65000)
        : (_showsBluetooth ? 1500000 : 500000);
    if (nowUs - _lastVisionTelemetryUs < minIntervalUs) return;
    final includeMini =
        !frontHands &&
        !_showsBluetooth &&
        (nowUs - _lastMiniFrameVisionUs >= 500000);
    final payloadMap = frontHands
        ? _visionService.nextFrontHandTelemetry(
            previousCaptureUs: _lastFrontHandCaptureUs,
          )
        : _visionService.buildVisionTelemetryPayload(
            includeMiniFrame: includeMini,
          );
    if (payloadMap == null) return;
    try {
      if (fastLink == null || !fastLink.trySendVision(payloadMap)) {
        if (fastLink != null && nowUs - _lastVisionTelemetryUs < bleHandsUs) {
          return;
        }
        ws.add(jsonEncode(payloadMap));
      }
      if (frontHands) {
        _lastFrontHandCaptureUs =
            payloadMap[VrJoystickConstants.fieldHandFrameUs] as int;
      }
      _lastVisionTelemetryUs = nowUs;
      if (includeMini) _lastMiniFrameVisionUs = nowUs;
    } catch (_) {
      _onDisconnected(ws);
    }
  }

  void _sendState({bool force = false}) {
    final ws = _socket;
    if (ws != null && ws.isOpen && _isConnected && (_isForeground || force)) {
      _sendPassthroughControlMessage();
      final driving = _steering.state;
      final isDriving = _activeMode == RemoteControllerMode.driving;
      final isLaserOverBle =
          _showsBluetooth && _activeMode == RemoteControllerMode.laser;
      final wireModeName = isLaserOverBle
          ? RemoteControllerMode.joystick.name
          : _activeMode.name;
      final measuredRangeMeters = _visionService.currentRangeMeters;
      final liveRangeMeters = measuredRangeMeters == null
          ? null
          : (measuredRangeMeters * 100.0).round() / 100.0;
      final quality = _linkQuality;
      final bridgeHz =
          !_showsBluetooth && (_desktopBridge?.stationConnected ?? false)
          ? _desktopBridge!.recommendedJoystickHz
          : 60;
      final customInterval = quality == null
          ? (bridgeHz >= 120 ? const Duration(microseconds: 8000) : null)
          : (quality.recommendedHz >= 120 || bridgeHz >= 120
                ? const Duration(microseconds: 8000)
                : (quality.isUdpUpgraded ||
                          quality.transport ==
                              VrControllerFastTransport.bleSinglePacket
                      ? VrControllerStatePacer.socketAnalogInterval
                      : VrControllerStatePacer.bleAnalogInterval));
      final isBluetoothPacing =
          (widget.transportType == VrTransportType.bluetoothLe &&
              !_useWifiOverride &&
              !_isDockWifiExternalLink) &&
          !(quality?.isUdpUpgraded ?? false);
      if (ws is VrCompactGamepadCapableLink &&
          (ws as VrCompactGamepadCapableLink).supportsCompactGamepadFrames &&
          _activeSearchQuery == null &&
          !_searchSubmittedPulse) {
        final modeIdx = switch (wireModeName) {
          VrJoystickConstants.modeLaser => 1,
          VrJoystickConstants.modeDriving => 2,
          VrJoystickConstants.modeNes => 3,
          _ => 0,
        };
        final frame = VrCompactGamepadFrame(
          sequence: _sequence,
          senderTimestampMicroseconds: DateTime.now().microsecondsSinceEpoch,
          orientation: _orientation.clone(),
          angularVelocity: _angularVelocity.clone(),
          stickX: isDriving ? 0.0 : _stickX,
          stickY: isDriving ? 0.0 : _stickY,
          lookX: isDriving ? 0.0 : _lookX,
          lookY: isDriving ? 0.0 : _lookY,
          laserX: _laserStickX,
          laserY: _laserStickY,
          steering: isDriving ? driving.steering : 0.0,
          drivingTilt: isDriving ? _steering.drivingTiltAt(_nowUs) : 0.0,
          throttle: isDriving ? driving.throttle : 0.0,
          brake: isDriving ? driving.brake : 0.0,
          modeIndex: modeIdx,
          hostModeRevision: _hostModeSession.revision,
          trigger: _triggerActive || (!isDriving && _btnRActive),
          action: _actionActive || _btnBActive,
          btnA: _btnAActive,
          btnB: _btnBActive,
          btnX: _btnXActive,
          btnY: _btnYActive,
          btnL: _btnLActive,
          btnR: _btnRActive,
          btnZL: _btnZLActive || _turboLocked,
          btnZR: _btnZRActive,
          btnGrip: _btnGripActive,
          stickClick: _stickClickActive,
          recenter: _recenterTriggered,
          moveAtEdge:
              _activeMode == RemoteControllerMode.joystick && _moveAtEdge,
          dpadUp: _dpadY > 0.5,
          dpadDown: _dpadY < -0.5,
          dpadLeft: _dpadX < -0.5,
          dpadRight: _dpadX > 0.5,
          laserSlideActive: _isLaserSlideActive || isLaserOverBle,
          controllerVisible: _controllerVisible,
          pointerPoseReady: _pointerPoseReady,
          drivingPaused: isDriving && driving.paused,
          motionAvailable: _motionCapability == VrMotionCapability.available,
          passthroughActive: _passthroughGesture.passthroughActive,
          spatialHudVisible: _spatialHudVisible,
          passthroughMix: _passthroughGesture.passthroughMix,
          rangeMeters: liveRangeMeters,
        );
        if (!_statePacer.shouldSendCompact(
          frame,
          nowUs: _nowUs,
          bluetooth: isBluetoothPacing,
          force: force,
          customAnalogInterval: customInterval,
        )) {
          return;
        }
        _sequence = (_sequence + 1) & 0xFFFFFFFF;
        try {
          ws.add(frame);
        } catch (_) {
          _onDisconnected(ws);
        }
        return;
      }
      final state = <String, Object?>{
        VrJoystickConstants.fieldHostModeRevision: _hostModeSession.revision,
        VrJoystickConstants.fieldQx: _orientation.x,
        VrJoystickConstants.fieldQy: _orientation.y,
        VrJoystickConstants.fieldQz: _orientation.z,
        VrJoystickConstants.fieldQw: _orientation.w,
        VrJoystickConstants.fieldWx: _angularVelocity.x,
        VrJoystickConstants.fieldWy: _angularVelocity.y,
        VrJoystickConstants.fieldWz: _angularVelocity.z,
        VrJoystickConstants.fieldStickX: isDriving ? 0.0 : _stickX,
        VrJoystickConstants.fieldStickY: isDriving ? 0.0 : _stickY,
        VrJoystickConstants.fieldDpadX: isDriving ? 0.0 : _dpadX,
        VrJoystickConstants.fieldDpadY: isDriving ? 0.0 : _dpadY,
        VrJoystickConstants.fieldMoveAtEdge:
            _activeMode == RemoteControllerMode.joystick && _moveAtEdge,
        VrJoystickConstants.fieldTx: isDriving ? 0.0 : _stickX,
        VrJoystickConstants.fieldTy: isDriving ? 0.0 : _stickY,
        VrJoystickConstants.fieldLookX: isDriving ? 0.0 : _lookX,
        VrJoystickConstants.fieldLookY: isDriving ? 0.0 : _lookY,
        VrJoystickConstants.fieldTurn: isDriving ? 0.0 : _lookX,
        VrJoystickConstants.fieldTurnRate: isDriving ? 0.0 : _lookX,
        VrJoystickConstants.fieldPitchRate: isDriving ? 0.0 : _lookY,
        VrJoystickConstants.fieldLookPitch: isDriving ? 0.0 : _lookY,
        VrJoystickConstants.fieldLaserX: _laserStickX,
        VrJoystickConstants.fieldLaserY: _laserStickY,
        VrJoystickConstants.fieldLaserSlideActive:
            _isLaserSlideActive || isLaserOverBle,
        VrJoystickConstants.fieldAimX: _laserStickX,
        VrJoystickConstants.fieldAimY: _laserStickY,
        VrJoystickConstants.fieldRecenter: _recenterTriggered,
        VrJoystickConstants.fieldControllerVisible: _controllerVisible,
        VrJoystickConstants.fieldPointerPoseReady: _pointerPoseReady,
        VrJoystickConstants.fieldRangeMeters: liveRangeMeters,
        VrJoystickConstants.fieldTrigger:
            _triggerActive || (!isDriving && _btnRActive),
        VrJoystickConstants.fieldAction: _actionActive || _btnBActive,
        VrJoystickConstants.fieldBtnA: _btnAActive,
        VrJoystickConstants.fieldBtnB: _btnBActive,
        VrJoystickConstants.fieldBtnX: _btnXActive,
        VrJoystickConstants.fieldBtnY: _btnYActive,
        VrJoystickConstants.fieldBtnL: _btnLActive,
        VrJoystickConstants.fieldBtnR: _btnRActive,
        VrJoystickConstants.fieldBtnZL: _btnZLActive || _turboLocked,
        VrJoystickConstants.fieldBtnZR: _btnZRActive,
        VrJoystickConstants.fieldBtnGrip: _btnGripActive,
        VrJoystickConstants.fieldStickClick: _stickClickActive,
        VrJoystickConstants.fieldMode: wireModeName,
        VrJoystickConstants.fieldSteering:
            _activeMode == RemoteControllerMode.driving
            ? driving.steering
            : 0.0,
        VrJoystickConstants.fieldDrivingTilt:
            _activeMode == RemoteControllerMode.driving
            ? _steering.drivingTiltAt(_nowUs)
            : 0.0,
        VrJoystickConstants.fieldThrottle:
            _activeMode == RemoteControllerMode.driving
            ? driving.throttle
            : 0.0,
        VrJoystickConstants.fieldBrake:
            _activeMode == RemoteControllerMode.driving ? driving.brake : 0.0,
        VrJoystickConstants.fieldDrivingPaused:
            _activeMode == RemoteControllerMode.driving && driving.paused,
        VrJoystickConstants.fieldMotionAvailable:
            _motionCapability == VrMotionCapability.available,
        VrJoystickConstants.fieldSearchQuery: _activeSearchQuery,
        VrJoystickConstants.fieldSearchSubmitted: _searchSubmittedPulse,
        VrJoystickConstants.fieldPassthroughMix:
            _passthroughGesture.passthroughMix,
        VrJoystickConstants.fieldPassthroughActive:
            _passthroughGesture.passthroughActive,
        VrJoystickConstants.fieldSpatialHudVisible: _spatialHudVisible,
      };
      if (!_statePacer.shouldSend(
        state,
        nowUs: _nowUs,
        bluetooth: isBluetoothPacing,
        force: force,
        customAnalogInterval: customInterval,
      )) {
        return;
      }
      final seq = _sequence;
      _sequence = (_sequence + 1) & 0xFFFFFFFF;
      final tsUs = DateTime.now().microsecondsSinceEpoch;

      final payload = jsonEncode({
        ...state,
        VrJoystickConstants.fieldSequence: seq,
        VrJoystickConstants.fieldTimestampUs: tsUs,
      });

      try {
        ws.add(payload);
      } catch (_) {
        _onDisconnected(ws);
      }
    }
  }

  void _recenterController() {
    _laserSteadyDwell.reset();
    _commitUi(() {
      _orientation = vm.Quaternion.identity();
      _angularVelocity.setZero();
      _laserYaw = 0.0;
      _laserPitch = 0.0;
      _laserStickX = 0.0;
      _laserStickY = 0.0;
      _laserSlideNormX = 0.0;
      _laserSlideNormY = 0.0;
      _lastGyroTime = null;
      _steering.calibrate(_wheelOrientation);
      _recenterTriggered = true;
    }, controls: true, laser: true, driving: true, telemetry: true);
    _hapticMedium();
    _sendState(force: true);
    _recenterResetTimer?.cancel();
    _recenterResetTimer = Timer(const Duration(milliseconds: 150), () {
      if (mounted) {
        _commitUi(() {
          _recenterTriggered = false;
        }, controls: true);
        _sendState();
      }
    });
  }

  @override
  void deactivate() {
    // Descendant gesture cancellation happens before this State.dispose, when
    // mounted alone cannot distinguish a closing controller from a live one.
    _surfaceMounted = false;
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    _surfaceMounted = true;
  }

  bool _acceptsSurfaceInput(int epoch) =>
      mounted &&
      _surfaceMounted &&
      _isForeground &&
      !_settingsOpen &&
      !_castDialogOpen &&
      epoch == _surfaceEpoch;

  @override
  void dispose() {
    _disposing = true;
    _connectionHapticTimer?.cancel();
    _connectionHapticTimer = null;
    _surfaceMounted = false;
    _detachLinkQuality(notify: false);
    _passthroughSettingsRevision.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _stopAutomaticReconnect();
    _cancelPendingConnection();
    _releaseInputs(send: true);
    _isForeground = false;
    _clearCast();
    _castPreview.dispose();
    _udpListener?.close();
    _gyroSub?.cancel();
    _accelSub?.cancel();
    _streamTimer?.cancel();
    _recenterResetTimer?.cancel();
    _laserClickPulseTimer?.cancel();
    _searchSubmitPulseTimer?.cancel();
    _gripHoldTimer?.cancel();
    _stickClickPulseTimer?.cancel();
    _visionService.removeListener(_onVisionServiceUpdated);
    _visionService.dispose();
    final socket = _socket;
    _socket = null;
    _linkSubscription?.cancel();
    _linkSubscription = null;
    if (socket != null) {
      Zone.root.run(() {
        unawaited(_closeLink(socket));
      });
    }
    _wordsphereController.dispose();
    _wordsphereTextController.dispose();
    _laserAimViewRevision.dispose();
    _ipController.dispose();
    Sint.delete<PhoneControllerSintController>(tag: _controllerTag, force: true);
    // The next/current route owns orientation. During replacement this dispose
    // runs after that route mounted and must not overwrite its portrait lock.
    super.dispose();
  }

  void _showIpConfigDialog() => _openSettings();

  void _openSettings() {
    if (_settingsOpen) return;
    _commitUi(() {
      _settingsOpen = true;
      _releaseInputs(send: true);
      _surfaceEpoch++;
    }, shell: true, settings: true, controls: true);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF101528),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: Color(0xFF00E5FF), width: 1.5),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return SafeArea(
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.90,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      OutlinedButton.icon(
                        key: const ValueKey(
                          VrJoystickConstants.keySettingsCastPreview,
                        ),
                        onPressed: () {
                          Sint.pop();
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) _openCast();
                          });
                        },
                        icon: const Icon(Icons.cast),
                        label: const Text(
                          VrJoystickTranslationConstants.castWifiTitle,
                        ),
                      ),
                      // Header
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Row(
                            children: [
                              Icon(
                                Icons.tune_rounded,
                                color: Color(0xFF00E5FF),
                                size: 22,
                              ),
                              SizedBox(width: 8),
                              Text(
                                VrJoystickTranslationConstants.settingsTitle,
                                style: TextStyle(
                                  color: Color(0xFF00E5FF),
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 1.0,
                                ),
                              ),
                            ],
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.close_rounded,
                              color: Colors.white70,
                            ),
                            onPressed: () => Sint.pop(),
                          ),
                        ],
                      ),
                      const Divider(color: Color(0xFF00E5FF), thickness: 0.5),
                      Text(
                        '${VrJoystickTranslationConstants.settingsVisorPrefix}$_targetDescription',
                        key: const ValueKey(
                          VrJoystickConstants.keyControllerPairingTarget,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                        ),
                      ),
                      const SizedBox(height: 6),

                      // Section 1: Modo del Mando
                      const Text(
                        VrJoystickTranslationConstants
                            .settingsControlModeSection,
                        style: TextStyle(
                          color: Color(0xFF00E5FF),
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 6),
                      _buildSettingsModeCard(
                        title: VrJoystickTranslationConstants
                            .settingsDualJoystickTitle,
                        subtitle: VrJoystickTranslationConstants
                            .settingsDualJoystickSubtitle,
                        icon: Icons.gamepad_rounded,
                        isSelected:
                            _activeMode == RemoteControllerMode.joystick,
                        onTap: () {
                          _selectMode(RemoteControllerMode.joystick);
                          setModalState(() {});
                        },
                      ),
                      const SizedBox(height: 8),
                      _buildSettingsModeCard(
                        title: VrJoystickTranslationConstants.laserOneHandBadge,
                        subtitle: VrJoystickTranslationConstants
                            .statusLaserOneHandReady,
                        icon: Icons.bolt_rounded,
                        isSelected: _activeMode == RemoteControllerMode.laser,
                        onTap: () {
                          _selectMode(RemoteControllerMode.laser);
                          setModalState(() {});
                          Sint.pop();
                        },
                      ),
                      const SizedBox(height: 8),
                      _buildSettingsModeCard(
                        title:
                            VrJoystickTranslationConstants.settingsDrivingTitle,
                        subtitle: VrJoystickTranslationConstants
                            .settingsDrivingSubtitle,
                        icon: Icons.sports_motorsports_rounded,
                        isSelected: _activeMode == RemoteControllerMode.driving,
                        onTap: () {
                          _selectMode(RemoteControllerMode.driving);
                          setModalState(() {});
                          Sint.pop();
                        },
                      ),
                      const SizedBox(height: 12),

                      // Section 2: Conexión con Visor Padre
                      const Text(
                        VrJoystickTranslationConstants
                            .settingsParentConnectionSection,
                        style: TextStyle(
                          color: Color(0xFF00E5FF),
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF080816),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.white12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (widget.allowWifiConnection &&
                                widget.linkConnector != null) ...[
                              SegmentedButton<bool>(
                                key: const ValueKey(
                                  VrJoystickConstants
                                      .keyControllerTransportSelector,
                                ),
                                segments: const [
                                  ButtonSegment(
                                    value: false,
                                    icon: Icon(
                                      Icons.bluetooth_rounded,
                                      size: 16,
                                    ),
                                    label: Text(
                                      VrJoystickTranslationConstants
                                          .transportBluetoothLe,
                                      style: TextStyle(fontSize: 11),
                                    ),
                                  ),
                                  ButtonSegment(
                                    value: true,
                                    icon: Icon(Icons.wifi_rounded, size: 16),
                                    label: Text(
                                      VrJoystickTranslationConstants
                                          .transportWifiLocal,
                                      style: TextStyle(fontSize: 11),
                                    ),
                                  ),
                                ],
                                selected: {_useWifiOverride},
                                onSelectionChanged: (val) {
                                  if (!widget.allowWifiConnection) return;
                                  final next = val.single;
                                  _editConnectionTarget();
                                  setModalState(() => _useWifiOverride = next);
                                  _commitUi(() => _useWifiOverride = next, connection: true);
                                },
                              ),
                              const SizedBox(height: 8),
                            ],
                            Row(
                              children: [
                                Expanded(
                                  child:
                                      (_showsBluetooth ||
                                          _isDockWifiExternalLink)
                                      ? Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              _externalConnectionLabel,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 12,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              _isDockWifiExternalLink
                                                  ? VrJoystickTranslationConstants
                                                        .settingsDockWifiSubtitle
                                                  : _usesExternalLink
                                                  ? VrJoystickTranslationConstants
                                                        .settingsDirectBleSubtitle
                                                  : _bluetoothPairingNotice,
                                              style: const TextStyle(
                                                color: Colors.white54,
                                                fontSize: 10,
                                              ),
                                            ),
                                          ],
                                        )
                                      : TextField(
                                          controller: _ipController,
                                          onChanged: (_) {
                                            _editConnectionTarget();
                                            _commitUi(
                                              () => _targetEdited = true, connection: true);
                                          },
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 13,
                                          ),
                                          decoration: InputDecoration(
                                            isDense: true,
                                            filled: true,
                                            fillColor: const Color(0xFF101528),
                                            hintText:
                                                VrJoystickTranslationConstants
                                                    .settingsIpHint,
                                            hintStyle: const TextStyle(
                                              color: Colors.white30,
                                              fontSize: 11,
                                            ),
                                            border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              borderSide: const BorderSide(
                                                color: Color(0xFF00E5FF),
                                              ),
                                            ),
                                          ),
                                        ),
                                ),
                                const SizedBox(width: 8),
                                ElevatedButton(
                                  onPressed:
                                      _isConnecting || !_hasConnectionTarget
                                      ? null
                                      : () {
                                          Sint.pop();
                                          _connect();
                                        },
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: _isConnected
                                        ? const Color(0xFF10B981)
                                        : const Color(0xFF00E5FF),
                                    foregroundColor: Colors.black,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 10,
                                    ),
                                  ),
                                  child: Text(
                                    _primaryConnectButtonLabel,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${VrJoystickTranslationConstants.settingsStatusPrefix}$_status${VrJoystickTranslationConstants.settingsTransportMiddle}$_transportLabel${VrJoystickTranslationConstants.settingsRoleMiddle}${widget.isChildRole ? VrJoystickTranslationConstants.roleChildDirect : VrJoystickTranslationConstants.roleStandalone}',
                              style: const TextStyle(
                                color: Colors.white60,
                                fontSize: 9.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Section 3: Gestos & Recentrado
                      const Text(
                        VrJoystickTranslationConstants.settingsGesturesSection,
                        style: TextStyle(
                          color: Color(0xFF00E5FF),
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 4),
                      if (_activeMode == RemoteControllerMode.joystick)
                        SwitchListTile(
                          key: const ValueKey(
                            VrJoystickConstants.keyControllerMotionLookToggle,
                          ),
                          contentPadding: EdgeInsets.zero,
                          value: _motionLookEnabled,
                          activeThumbColor: const Color(0xFFFF9100),
                          title: const Text(
                            VrJoystickTranslationConstants
                                .settingsMotionLookTitle,
                            style: TextStyle(color: Colors.white, fontSize: 12),
                          ),
                          subtitle: const Text(
                            VrJoystickTranslationConstants
                                .settingsMotionLookSubtitle,
                            style: TextStyle(
                              color: Colors.white60,
                              fontSize: 10,
                            ),
                          ),
                          onChanged: (enabled) {
                            _commitUi(() {
                              _motionLookEnabled = enabled;
                              _motionLook.reset();
                              _updateJoystick();
                            }, settings: true, controls: true);
                            unawaited(_persistMotionLook(enabled));
                            _sendState(force: true);
                            setModalState(() {});
                          },
                        ),
                      SwitchListTile(
                        key: const ValueKey(
                          VrJoystickConstants.keyControllerVisibilityToggle,
                        ),
                        contentPadding: EdgeInsets.zero,
                        value: _controllerVisible,
                        activeThumbColor: const Color(0xFF00E5FF),
                        title: const Text(
                          VrJoystickTranslationConstants
                              .settingsShowInVisorTitle,
                          style: TextStyle(color: Colors.white, fontSize: 12),
                        ),
                        subtitle: const Text(
                          VrJoystickTranslationConstants
                              .settingsShowInVisorSubtitle,
                          style: TextStyle(color: Colors.white60, fontSize: 10),
                        ),
                        onChanged: (val) {
                          _setControllerVisible(val);
                          setModalState(() {});
                        },
                      ),
                      SwitchListTile(
                        key: const ValueKey(
                          VrJoystickConstants.keyControllerShakeToggle,
                        ),
                        contentPadding: EdgeInsets.zero,
                        value: _shakeToToggleEnabled,
                        activeThumbColor: const Color(0xFF00E5FF),
                        title: const Text(
                          VrJoystickTranslationConstants
                              .settingsShakeToggleTitle,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        subtitle: const Text(
                          VrJoystickTranslationConstants
                              .settingsShakeToggleSubtitle,
                          style: TextStyle(color: Colors.white60, fontSize: 10),
                        ),
                        onChanged: (val) {
                          _commitUi(() => _shakeToToggleEnabled = val, settings: true);
                          _shakeDetector.reset();
                          setModalState(() {});
                        },
                      ),
                      const SizedBox(height: 4),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _hapticsEnabled,
                        activeThumbColor: const Color(0xFF00E5FF),
                        title: const Text(
                          VrJoystickTranslationConstants.settingsHapticsTitle,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        subtitle: const Text(
                          VrJoystickTranslationConstants
                              .settingsHapticsSubtitle,
                          style: TextStyle(color: Colors.white60, fontSize: 10),
                        ),
                        onChanged: (val) {
                          _commitUi(() => _hapticsEnabled = val, settings: true, controls: true);
                          setModalState(() {});
                          _persistHaptics(val);
                          if (val) {
                            _hapticLight();
                          }
                        },
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: _spatialHudVisible,
                        activeThumbColor: const Color(0xFF10B981),
                        title: const Text(
                          VrJoystickTranslationConstants
                              .settingsSpatialHudTitle,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        subtitle: const Text(
                          VrJoystickTranslationConstants
                              .settingsSpatialHudSubtitle,
                          style: TextStyle(color: Colors.white60, fontSize: 10),
                        ),
                        onChanged: (val) {
                          _toggleSpatialHud(val);
                          setModalState(() {});
                        },
                      ),
                      OutlinedButton.icon(
                        key: const ValueKey(
                          'controller-public-tracking-marker',
                        ),
                        onPressed: _openPublicTrackingMarker,
                        icon: const Icon(Icons.qr_code_2, size: 16),
                        label: const Text('Marcador de calibración'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF7DD3FC),
                        ),
                      ),
                      ListenableBuilder(
                        listenable: _visionService,
                        builder: (context, _) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SwitchListTile(
                              key: const ValueKey(
                                'controller-auxiliary-camera',
                              ),
                              contentPadding: EdgeInsets.zero,
                              value: _visionService.enableHardwareCameraStream,
                              activeThumbColor: const Color(0xFF10B981),
                              title: const Text(
                                'Cámara auxiliar',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                ),
                              ),
                              subtitle: const Text(
                                'Usa una lente de este mando. '
                                'Permanece activa aunque ocultes el HUD; la cámara del visor es independiente.',
                                style: TextStyle(
                                  color: Colors.white60,
                                  fontSize: 10,
                                ),
                              ),
                              onChanged: _cameraSettingsBusy
                                  ? null
                                  : (enabled) async {
                                      setModalState(
                                        () => _cameraSettingsBusy = true,
                                      );
                                      _visionService
                                              .enableHardwareCameraStream =
                                          enabled;
                                      try {
                                        if (enabled) {
                                          await _visionService.start();
                                        } else {
                                          _joystickHandsRequested = false;
                                          await _visionService
                                              .setHandDetectionEnabled(false);
                                          await _visionService.stop();
                                        }
                                      } finally {
                                        if (ctx.mounted) {
                                          setModalState(
                                            () => _cameraSettingsBusy = false,
                                          );
                                        } else {
                                          _cameraSettingsBusy = false;
                                        }
                                      }
                                    },
                            ),
                            if (_visionService.enableHardwareCameraStream) ...[
                              SwitchListTile(
                                key: const ValueKey(
                                  'controller-body-detection',
                                ),
                                contentPadding: EdgeInsets.zero,
                                value: _visionService.bodyDetectionEnabled,
                                activeThumbColor: const Color(0xFF10B981),
                                title: const Text(
                                  'Detección corporal',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                  ),
                                ),
                                subtitle: const Text(
                                  'Modelo local de 33 puntos, una persona. Usa resolución media '
                                  'y hasta 2 análisis/s con presupuesto adaptativo sobre esta misma cámara. No mide distancia.',
                                  style: TextStyle(
                                    color: Colors.white60,
                                    fontSize: 10,
                                  ),
                                ),
                                onChanged: _cameraSettingsBusy
                                    ? null
                                    : (enabled) async {
                                        setModalState(
                                          () => _cameraSettingsBusy = true,
                                        );
                                        try {
                                          await _visionService
                                              .setBodyDetectionEnabled(enabled);
                                        } finally {
                                          if (ctx.mounted) {
                                            setModalState(
                                              () => _cameraSettingsBusy = false,
                                            );
                                          } else {
                                            _cameraSettingsBusy = false;
                                          }
                                        }
                                      },
                              ),
                              if (_visionService.bodyDetectionEnabled)
                                _buildBodyInferenceDiagnostic(),
                              SwitchListTile(
                                key: const ValueKey(
                                  'controller-hand-detection',
                                ),
                                contentPadding: EdgeInsets.zero,
                                value: _visionService.handDetectionEnabled,
                                activeThumbColor: const Color(0xFF00E5FF),
                                title: const Text(
                                  'Manos 21 pts y Pinch (Tri-Cámara)',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                  ),
                                ),
                                subtitle: const Text(
                                  'Detecta ambas manos, profundidad y Pinch de 4 dedos '
                                  'desde el mando para fusionar con Visor y PC.',
                                  style: TextStyle(
                                    color: Colors.white60,
                                    fontSize: 10,
                                  ),
                                ),
                                onChanged: _cameraSettingsBusy
                                    ? null
                                    : (enabled) async {
                                        setModalState(
                                          () => _cameraSettingsBusy = true,
                                        );
                                        try {
                                          await _visionService
                                              .setHandDetectionEnabled(enabled);
                                          _joystickHandsRequested =
                                              _visionService.isFrontHandStream;
                                        } finally {
                                          if (ctx.mounted) {
                                            setModalState(
                                              () => _cameraSettingsBusy = false,
                                            );
                                          } else {
                                            _cameraSettingsBusy = false;
                                          }
                                        }
                                      },
                              ),
                              DropdownButton<String>(
                                key: const ValueKey(
                                  'controller-auxiliary-lens',
                                ),
                                isExpanded: true,
                                dropdownColor: const Color(0xFF101528),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                ),
                                value: _visionService.autoMultiplexLenses
                                    ? 'auto'
                                    : _visionService.activeRole,
                                items: const [
                                  DropdownMenuItem(
                                    value: 'rear',
                                    child: Text('Lente trasera · estable'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'front',
                                    child: Text('Lente frontal · estable'),
                                  ),
                                  DropdownMenuItem(
                                    value: 'auto',
                                    child: Text(
                                      'Auto · alterna lentes; no simultáneas',
                                    ),
                                  ),
                                ],
                                onChanged: _cameraSettingsBusy
                                    ? null
                                    : (mode) async {
                                        if (mode == null) return;
                                        setModalState(
                                          () => _cameraSettingsBusy = true,
                                        );
                                        try {
                                          await _visionService
                                              .setCameraLensMode(mode);
                                        } finally {
                                          if (ctx.mounted) {
                                            setModalState(
                                              () => _cameraSettingsBusy = false,
                                            );
                                          } else {
                                            _cameraSettingsBusy = false;
                                          }
                                        }
                                      },
                              ),
                              Text(
                                _cameraSettingsBusy
                                    ? 'Preparando cámara…'
                                    : _visionService.isCameraStreaming
                                    ? 'Activa · ${_visionService.cameraFramesProcessed} analizados · '
                                          '${_visionService.cameraFramesDropped} descartados · '
                                          'análisis ${(_visionService.lastCameraProcessingMicroseconds / 1000).toStringAsFixed(2)} ms'
                                    : _visionService.lastCameraError != null
                                    ? 'Cámara no disponible: ${_visionService.lastCameraError}'
                                    : 'Sin captura. Comprueba el permiso de cámara.',
                                key: const ValueKey(
                                  'controller-camera-performance',
                                ),
                                style: const TextStyle(
                                  color: Colors.white60,
                                  fontSize: 10,
                                ),
                              ),
                              SwitchListTile(
                                key: const ValueKey(
                                  'controller-auxiliary-preview-toggle',
                                ),
                                contentPadding: EdgeInsets.zero,
                                value: _showAuxiliaryCameraPreview,
                                activeThumbColor: const Color(0xFF10B981),
                                title: const Text(
                                  'Ver cámara auxiliar',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                  ),
                                ),
                                subtitle: const Text(
                                  'Vista local para orientar la lente seleccionada, '
                                  'compartiendo su captura activa.',
                                  style: TextStyle(
                                    color: Colors.white60,
                                    fontSize: 10,
                                  ),
                                ),
                                onChanged: (value) => setModalState(
                                  () => _showAuxiliaryCameraPreview = value,
                                ),
                              ),
                              if (_showAuxiliaryCameraPreview)
                                _buildAuxiliaryCameraPreview(),
                            ],
                            SwitchListTile(
                              key: const ValueKey(
                                'controller-experimental-sonar',
                              ),
                              contentPadding: EdgeInsets.zero,
                              value: _visionService.enableUltrasonicRanging,
                              activeThumbColor: const Color(0xFFFF9100),
                              title: const Text(
                                'Sondeo acústico experimental',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                ),
                              ),
                              subtitle: Text(
                                _visionService.ultrasonicUnavailable
                                    ? 'Sin medición calibrada disponible. Desactiva y activa para reintentar.'
                                    : 'Usa micrófono y altavoz. Sólo informa distancia con una medición calibrada; '
                                          'no es sensado por Wi-Fi o Bluetooth.',
                                style: const TextStyle(
                                  color: Colors.white60,
                                  fontSize: 10,
                                ),
                              ),
                              onChanged: (enabled) {
                                _visionService.enableUltrasonicRanging =
                                    enabled;
                                setModalState(() {});
                              },
                            ),
                          ],
                        ),
                      ),
                      SwitchListTile(
                        key: const ValueKey(
                          VrJoystickConstants.keyControllerDynamicOriginToggle,
                        ),
                        contentPadding: EdgeInsets.zero,
                        value: _dynamicTouchOriginEnabled,
                        activeThumbColor: const Color(0xFF00E5FF),
                        title: const Text(
                          VrJoystickTranslationConstants
                              .settingsDynamicOriginTitle,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        subtitle: const Text(
                          VrJoystickTranslationConstants
                              .settingsDynamicOriginSubtitle,
                          style: TextStyle(color: Colors.white60, fontSize: 10),
                        ),
                        onChanged: (val) {
                          _commitUi(() => _dynamicTouchOriginEnabled = val, settings: true, controls: true);
                          setModalState(() {});
                          unawaited(
                            _persistBoolPref(
                              VrJoystickConstants.prefKeyDynamicTouchOrigin,
                              val,
                            ),
                          );
                        },
                      ),
                      SwitchListTile(
                        key: const ValueKey(
                          VrJoystickConstants
                              .keyControllerCardinalDetentsToggle,
                        ),
                        contentPadding: EdgeInsets.zero,
                        value: _cardinalDetentsEnabled,
                        activeThumbColor: const Color(0xFF00E5FF),
                        title: const Text(
                          VrJoystickTranslationConstants
                              .settingsCardinalDetentsTitle,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        subtitle: const Text(
                          VrJoystickTranslationConstants
                              .settingsCardinalDetentsSubtitle,
                          style: TextStyle(color: Colors.white60, fontSize: 10),
                        ),
                        onChanged: (val) {
                          _commitUi(() => _cardinalDetentsEnabled = val, settings: true, controls: true);
                          setModalState(() {});
                          unawaited(
                            _persistBoolPref(
                              VrJoystickConstants.prefKeyCardinalDetentsEnabled,
                              val,
                            ),
                          );
                        },
                      ),
                      SwitchListTile(
                        key: const ValueKey(
                          VrJoystickConstants.keyControllerAutoWalkToggle,
                        ),
                        contentPadding: EdgeInsets.zero,
                        value: _autoWalkLockEnabled,
                        activeThumbColor: const Color(0xFF10B981),
                        title: const Text(
                          VrJoystickTranslationConstants
                              .settingsAutoWalkLockTitle,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        subtitle: const Text(
                          VrJoystickTranslationConstants
                              .settingsAutoWalkLockSubtitle,
                          style: TextStyle(color: Colors.white60, fontSize: 10),
                        ),
                        onChanged: (val) {
                          _commitUi(() {
                            _autoWalkLockEnabled = val;
                            if (!val) {
                              _leftAutoWalkController.reset();
                              _moveAtEdge = false;
                              _moveResponse.reset();
                              _updateJoystick();
                            }
                          }, settings: true, controls: true);
                          setModalState(() {});
                          unawaited(
                            _persistBoolPref(
                              VrJoystickConstants.prefKeyAutoWalkLockEnabled,
                              val,
                            ),
                          );
                          _sendState(force: true);
                        },
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        VrJoystickTranslationConstants
                            .settingsRightLookModeTitle,
                        style: TextStyle(
                          color: Color(0xFFFF9100),
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 6),
                      SegmentedButton<VrRightStickLookMode>(
                        key: const ValueKey(
                          VrJoystickConstants
                              .keyControllerRightLookModeSelector,
                        ),
                        segments: const [
                          ButtonSegment(
                            value: VrRightStickLookMode.smoothDualAxis,
                            label: Text(
                              VrJoystickTranslationConstants
                                  .rightLookModeSmoothLabel,
                              style: TextStyle(fontSize: 10),
                            ),
                          ),
                          ButtonSegment(
                            value: VrRightStickLookMode.comfortSnapTurn,
                            label: Text(
                              VrJoystickTranslationConstants
                                  .rightLookModeSnapLabel,
                              style: TextStyle(fontSize: 10),
                            ),
                          ),
                          ButtonSegment(
                            value: VrRightStickLookMode.flickStick,
                            label: Text(
                              VrJoystickTranslationConstants
                                  .rightLookModeFlickLabel,
                              style: TextStyle(fontSize: 10),
                            ),
                          ),
                          ButtonSegment(
                            value: VrRightStickLookMode.inertialTrackball,
                            label: Text(
                              VrJoystickTranslationConstants
                                  .rightLookModeTrackballLabel,
                              style: TextStyle(fontSize: 10),
                            ),
                          ),
                        ],
                        selected: {_rightStickLookMode},
                        onSelectionChanged: (selection) {
                          final next = selection.first;
                          _commitUi(() {
                            _rightStickLookMode = next;
                            _flickStickController.reset();
                            _inertialTrackballController.reset();
                            _updateJoystick();
                          }, settings: true, controls: true);
                          setModalState(() {});
                          unawaited(_persistRightStickLookMode(next));
                          _hapticClick();
                          _sendState(force: true);
                        },
                      ),
                      const SizedBox(height: 8),
                      ValueListenableBuilder<int>(
                        valueListenable: _passthroughSettingsRevision,
                        builder: (context, revision, child) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF080816),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: _passthroughGesture.passthroughActive
                                  ? const Color(0xFF00E5FF)
                                  : Colors.white12,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  const Expanded(
                                    child: Text(
                                      VrJoystickTranslationConstants
                                          .settingsBreakthroughTitle,
                                      style: TextStyle(
                                        color: Color(0xFF00E5FF),
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    _passthroughStatus,
                                    key: const ValueKey(
                                      'joystick_passthrough_settings_status',
                                    ),
                                    style: const TextStyle(
                                      color: Color(0xFF10B981),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              const Text(
                                VrJoystickTranslationConstants
                                    .settingsBreakthroughSubtitle,
                                style: TextStyle(
                                  color: Colors.white60,
                                  fontSize: 9.5,
                                ),
                              ),
                              Slider(
                                key: const ValueKey(
                                  'joystick_passthrough_settings_slider',
                                ),
                                value: _passthroughGesture.passthroughMix,
                                min: 0.0,
                                max: 1.0,
                                activeColor: const Color(0xFF00E5FF),
                                inactiveColor: Colors.white24,
                                onChanged: !_canControlPassthrough
                                    ? null
                                    : (val) {
                                        _setBreakthroughMix(val);
                                        setModalState(() {});
                                      },
                                // A deliberate release also reapplies the same
                                // chosen mix after the visor was switched OFF.
                                onChangeEnd: _canControlPassthrough
                                    ? _setBreakthroughMix
                                    : null,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      OutlinedButton.icon(
                        onPressed: () {
                          _recenterController();
                          Sint.pop();
                        },
                        icon: const Icon(
                          Icons.filter_center_focus_rounded,
                          size: 16,
                        ),
                        label: const Text(
                          VrJoystickTranslationConstants.settingsRecenterNow,
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF00E5FF),
                          side: const BorderSide(color: Color(0xFF00E5FF)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    ).whenComplete(() {
      if (mounted) _commitUi(() => _settingsOpen = false, settings: true, laser: true);
    });
  }

  Widget _buildAuxiliaryCameraPreview() {
    final controller = _visionService.previewController;
    if (controller == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Text(
          'Esperando la captura de la lente seleccionada…',
          style: TextStyle(color: Colors.white60, fontSize: 10),
        ),
      );
    }
    final lens = switch (controller.description.lensDirection) {
      CameraLensDirection.front => 'Frontal del mando',
      CameraLensDirection.back => 'Trasera del mando',
      CameraLensDirection.external => 'Lente externa del mando',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '$lens · vista local',
          key: const ValueKey('controller-auxiliary-preview-lens'),
          style: const TextStyle(color: Color(0xFF7DD3FC), fontSize: 11),
        ),
        const SizedBox(height: 6),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360, maxHeight: 220),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              // CameraPreview uses the active controller's native texture and
              // applies device orientation/aspect ratio without a YUV copy.
              child: CameraPreview(controller, key: ObjectKey(controller)),
            ),
          ),
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  void _sendPublicTrackingMarker() {
    final configuration = _trackingMarkerConfiguration;
    final socket = _socket;
    if (!_isConnected ||
        socket == null ||
        !socket.isOpen ||
        configuration == null) {
      return;
    }
    try {
      socket.add(jsonEncode(configuration.toMessage()));
    } catch (_) {
      _onDisconnected(socket);
    }
  }

  Future<void> _announceAiCapabilities(
    VrControllerLink socket,
    int generation,
  ) async {
    final coProcessor =
        widget.aiCoProcessor ?? VrJoystickAiCoProcessor.defaultCoProcessor;
    if (coProcessor == null) return;
    try {
      final caps = await coProcessor.probeCapabilities();
      if (!mounted ||
          !_isConnected ||
          generation != _socketGeneration ||
          !identical(_socket, socket) ||
          !socket.isOpen) {
        return;
      }
      socket.add(
        jsonEncode({
          VrJoystickConstants.fieldType:
              VrJoystickConstants.aiCapabilitiesMessageType,
          'supported': caps.supported,
          'engine': caps.engineLabel,
          'ramMb': caps.ramMb,
        }),
      );
    } catch (_) {
      // Optional AI capability discovery must never disrupt controller input.
    }
  }

  bool _acceptHapticPulse(Object? data) {
    if (data is! String || data.length > 160) return false;
    if (!data.contains(VrJoystickConstants.hapticPulseMessageType)) {
      return false;
    }
    try {
      final decoded = jsonDecode(data);
      if (decoded is! Map<String, dynamic> ||
          decoded[VrJoystickConstants.fieldType] !=
              VrJoystickConstants.hapticPulseMessageType) {
        return false;
      }
      if (!_hapticsEnabled) return true;
      switch (decoded['p']) {
        case 'heavy':
          HapticFeedback.heavyImpact();
          break;
        case 'medium':
          HapticFeedback.mediumImpact();
          break;
        default:
          HapticFeedback.selectionClick();
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  bool _acceptAiInferRequest(
    Object? data,
    VrControllerLink socket,
    int generation,
  ) {
    if (data is! String || data.length > 4096) return false;
    Object? decoded;
    try {
      decoded = jsonDecode(data);
    } catch (_) {
      return false;
    }
    if (decoded is! Map<String, dynamic> ||
        decoded[VrJoystickConstants.fieldType] !=
            VrJoystickConstants.aiInferRequestMessageType) {
      return false;
    }
    final reqId = decoded['reqId'];
    final prompt = decoded['prompt'];
    final sys = decoded['sys'];
    final maxTok = decoded['maxTok'];
    if (reqId is! String ||
        reqId.isEmpty ||
        reqId.length > 48 ||
        prompt is! String ||
        prompt.trim().isEmpty ||
        prompt.length > 2048 ||
        (sys != null && (sys is! String || sys.length > 1024))) {
      return true;
    }
    final coProcessor =
        widget.aiCoProcessor ?? VrJoystickAiCoProcessor.defaultCoProcessor;
    if (coProcessor == null) {
      try {
        socket.add(
          jsonEncode({
            VrJoystickConstants.fieldType:
                VrJoystickConstants.aiInferResponseMessageType,
            'reqId': reqId,
            'ok': false,
            'text': '',
            'engine': 'unavailable',
          }),
        );
      } catch (_) {}
      return true;
    }
    final boundedMaxTokens = (maxTok is int ? maxTok : 160).clamp(32, 320);
    unawaited(() async {
      try {
        final result = await coProcessor.infer(
          prompt: prompt,
          systemPrompt: sys as String?,
          maxTokens: boundedMaxTokens,
        );
        if (!mounted ||
            !_isConnected ||
            generation != _socketGeneration ||
            !identical(_socket, socket) ||
            !socket.isOpen) {
          return;
        }
        var replyText = result.text.trim();
        // Keep UTF-8 payload well below 1023-byte BLE GATT control frame ceiling.
        while (utf8.encode(replyText).length > 760 && replyText.length > 32) {
          replyText =
              '${replyText.substring(0, (replyText.length * 0.85).floor())}…';
        }
        socket.add(
          jsonEncode({
            VrJoystickConstants.fieldType:
                VrJoystickConstants.aiInferResponseMessageType,
            'reqId': reqId,
            'ok': result.ok && replyText.isNotEmpty,
            'text': replyText,
            'engine': result.engineLabel,
          }),
        );
      } catch (_) {
        if (mounted &&
            _isConnected &&
            generation == _socketGeneration &&
            identical(_socket, socket) &&
            socket.isOpen) {
          try {
            socket.add(
              jsonEncode({
                VrJoystickConstants.fieldType:
                    VrJoystickConstants.aiInferResponseMessageType,
                'reqId': reqId,
                'ok': false,
                'text': '',
                'engine': 'error',
              }),
            );
          } catch (_) {}
        }
      }
    }());
    return true;
  }

  Future<void> _openPublicTrackingMarker() async {
    final resend = Timer.periodic(
      const Duration(milliseconds: 1500),
      (_) => _sendPublicTrackingMarker(),
    );
    try {
      await Sint.to<void>(
        () => VrPublicTrackingMarkerPage(
          initialConfiguration: _trackingMarkerConfiguration,
          onConfiguration: (configuration) {
            _trackingMarkerConfiguration = configuration;
            _sendPublicTrackingMarker();
          },
        ),
      );
    } finally {
      resend.cancel();
    }
  }

  Widget _buildBodyInferenceDiagnostic() {
    final joints = _visionService.bodyLandmarks;
    final reliable = joints
        .where((joint) => joint.inFrameLikelihood >= .5)
        .length;
    final state = switch (_visionService.bodyStatus) {
      'ready' =>
        'Esqueleto estimado · $reliable/${joints.length} puntos con visibilidad ≥50%',
      'no_person' => 'Modelo activo · sin propuesta corporal',
      'thermal_backoff' =>
        'Análisis pausado por temperatura · nivel ${_visionService.bodyThermalStatus ?? '—'}',
      'confirming_pose' =>
        'Propuesta en comprobación · ${_visionService.bodyStableFrames} imágenes estables',
      'rejected_pose' => 'Propuesta descartada por visibilidad o geometría',
      'stale' => 'Detección caducada · esperando imagen reciente',
      'waiting_for_camera' ||
      'waiting_for_frame' => 'Preparando captura para el modelo…',
      'unsupported_resolution' =>
        'Resolución insuficiente: requiere al menos 480×360',
      'unavailable' => 'Modelo no disponible en esta plataforma',
      _ => 'Estado del modelo: ${_visionService.bodyStatus}',
    };
    final latency = _visionService.bodyInferenceMs;
    final roundTrip = _visionService.bodyRoundTripMs;
    final du = _visionService.bodyDisplacementU;
    final dv = _visionService.bodyDisplacementV;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        key: const ValueKey('controller-body-diagnostic'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            state,
            style: const TextStyle(color: Color(0xFF7DD3FC), fontSize: 10),
          ),
          if (_visionService.bodyStatus == 'thermal_backoff')
            Text(
              'Reintento en al menos ${((_visionService.bodyRetryAfterMs ?? 2000) / 1000).toStringAsFixed(0)} s. '
              'Sin puntos corporales vigentes durante la pausa.',
              style: const TextStyle(color: Colors.white60, fontSize: 10),
            ),
          if (latency != null || roundTrip != null)
            Text(
              'ML Kit local · inferencia ${latency?.toStringAsFixed(1) ?? '—'} ms · '
              'total ${roundTrip?.toStringAsFixed(1) ?? '—'} ms · '
              'máximo ${_visionService.bodyInferenceMaxHz.toStringAsFixed(1)} análisis/s · '
              '${_visionService.bodyInferenceFramesDropped} imágenes omitidas',
              style: const TextStyle(color: Colors.white60, fontSize: 10),
            ),
          Text(
            '${_visionService.bodyRawLandmarkCount} puntos propuestos · '
            'filtro: ${_visionService.bodyGateReason}. Una propuesta aceptada todavía puede ser incorrecta.',
            style: const TextStyle(color: Colors.white60, fontSize: 10),
          ),
          if (du != null && dv != null)
            Text(
              'Cambio 2D desde la referencia: X ${(du * 100).toStringAsFixed(1)}%, '
              'Y ${(dv * 100).toStringAsFixed(1)}% de la imagen. '
              'Incluye movimiento de la cámara; no identifica personas ni acciones.',
              style: const TextStyle(color: Colors.white60, fontSize: 10),
            ),
          if (_showAuxiliaryCameraPreview && joints.isNotEmpty) ...[
            const SizedBox(height: 6),
            const Text(
              'Mapa 2D del modelo · imagen orientada, sin espejo',
              style: TextStyle(color: Colors.white60, fontSize: 10),
            ),
            SizedBox(
              height: 120,
              child: CustomPaint(
                painter: _BodyLandmarkDiagnosticPainter(joints),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSettingsModeCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF00E5FF).withValues(alpha: 0.15)
              : const Color(0xFF080816),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? const Color(0xFF00E5FF) : Colors.white12,
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              color: isSelected ? const Color(0xFF00E5FF) : Colors.white60,
              size: 20,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: isSelected
                          ? const Color(0xFF00E5FF)
                          : Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 8.5,
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected)
              const Icon(
                Icons.check_circle_rounded,
                color: Color(0xFF00E5FF),
                size: 16,
              ),
          ],
        ),
      ),
    );
  }

  EdgeInsets _joystickSafeInsets(BuildContext context) {
    final padding = MediaQuery.viewPaddingOf(context);
    // Keep horizontal camera-cutout clearance, while using minimal vertical
    // margins so both Left & Right joystick decks stretch full screen height
    // (top to bottom) without losing ~60 dp to Android edge-gesture bars.
    return EdgeInsets.fromLTRB(
      padding.left,
      math.min(padding.top, 4.0),
      padding.right,
      math.min(padding.bottom, 4.0),
    );
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    _ui.shellRevision.value;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (_activeMode == RemoteControllerMode.nes) {
          final insets = _joystickSafeInsets(context);
          if (_nesSize != null &&
              (_nesSize != constraints.biggest || _nesInsets != insets)) {
            _releaseInputs(send: true);
            _surfaceEpoch++;
          }
          _nesSize = constraints.biggest;
          _nesInsets = insets;
        } else if (_activeMode == RemoteControllerMode.joystick) {
          final insets = _joystickSafeInsets(context);
          if (_joystickSize != null &&
              (_joystickSize != constraints.biggest ||
                  _joystickInsets != insets)) {
            _releaseInputs(send: true);
            _surfaceEpoch++;
          }
        }
        // Geometry invalidation precedes the keyed surface. Its first new press
        // must not trigger another subtree replacement with the same epoch.
        return _buildControllerBody(context);
      },
    );
  });

  Widget _buildControllerBody(BuildContext context) {
    if (_activeMode != RemoteControllerMode.laser) {
      // Bands reach the available display edges. Insets protect labels and
      // central settings only, never add a dead footer beneath X/A.
      return Scaffold(
        backgroundColor: const Color(0xFF080816),
        body: KeyedSubtree(
          key: ValueKey(
            '${VrJoystickConstants.keyControllerSurfacePrefix}$_surfaceEpoch',
          ),
          child: _activeMode == RemoteControllerMode.driving
              ? _buildDrivingLayout()
              : _activeMode == RemoteControllerMode.nes
              ? _buildNesLayout()
              : _buildJoystickLayout(),
        ),
      );
    }
    return Scaffold(
      backgroundColor: const Color(0xFF080816),
      appBar: AppBar(
        backgroundColor: const Color(0xFF101528),
        toolbarHeight: 40,
        titleSpacing: 10,
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.sports_esports_rounded,
                color: Color(0xFF00E5FF),
                size: 18,
              ),
              SizedBox(width: 8),
              Text(
                VrJoystickTranslationConstants.appBar3DofTitle,
                style: TextStyle(
                  color: Color(0xFF00E5FF),
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.0,
                ),
              ),
            ],
          ),
        ),
        actions: [
          Obx(() {
            _ui.connectionRevision.value;
            return _buildConnectionPill();
          }),
          const SizedBox(width: 2),
          IconButton(
            key: const ValueKey(VrJoystickConstants.keyJoystickMusicToggle),
            icon: const Icon(
              Icons.headphones_rounded,
              color: Color(0xFFF97316),
              size: 19,
            ),
            tooltip: 'Música Gigmeout',
            onPressed: _sendMusicToggleCommand,
          ),
          IconButton(
            icon: const Icon(
              Icons.filter_center_focus_rounded,
              color: Color(0xFF00E5FF),
              size: 19,
            ),
            tooltip: VrJoystickTranslationConstants.tooltipRecenterView,
            onPressed: _recenterController,
          ),
          IconButton(
            icon: const Icon(
              Icons.settings_rounded,
              color: Color(0xFF00E5FF),
              size: 19,
            ),
            tooltip: VrJoystickTranslationConstants.tooltipSettingsAndMode,
            onPressed: _openSettings,
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.isChildRole &&
                  MediaQuery.sizeOf(context).height >= 340) ...[
                Obx(() {
                  _ui.connectionRevision.value;
                  return _buildChildRoleBanner();
                }),
                const SizedBox(height: 4),
              ],

              // Active Controller Surface (Dual Joystick vs Laser)
              Expanded(
                child: KeyedSubtree(
                  key: ValueKey(
                    '${VrJoystickConstants.keyControllerSurfacePrefix}$_surfaceEpoch',
                  ),
                  child: switch (_activeMode) {
                    RemoteControllerMode.joystick => _buildJoystickLayout(),
                    RemoteControllerMode.laser => _buildLaserPointerLayout(),
                    RemoteControllerMode.driving => _buildDrivingLayout(),
                    RemoteControllerMode.nes => _buildNesLayout(),
                  },
                ),
              ),

              const SizedBox(height: 3),

              Obx(() {
                _ui.connectionRevision.value;
                if (!(_isConnected &&
                    _linkQuality?.advisory != null &&
                    _dismissedAdvisoryCode != _linkQuality!.advisory!.code &&
                    MediaQuery.sizeOf(context).height >= 360)) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: _buildLinkAdvisoryBanner(_linkQuality!.advisory!),
                );
              }),

              // Real-time Telemetry Bar
              Obx(() {
                _ui.telemetryRevision.value;
                _ui.connectionRevision.value;
                _ui.laserRevision.value;
                _ui.settingsRevision.value;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildTelemetryBar(),
                    if (_motionCapability != VrMotionCapability.available)
                      Text(
                        _motionCapability == VrMotionCapability.checking
                            ? VrJoystickTranslationConstants.gyroCheckingNotice
                            : VrJoystickTranslationConstants
                                  .gyroUnavailableNotice,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.amber,
                          fontSize: 10,
                        ),
                      ),
                  ],
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildChildRoleBanner() {
    final syncing = _isConnecting && !_isConnected;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: syncing ? 5 : 3),
      decoration: BoxDecoration(
        color: const Color(0xFF00E5FF).withValues(alpha: syncing ? 0.20 : 0.08),
        borderRadius: BorderRadius.circular(8),
        border: syncing
            ? Border.all(color: const Color(0xFF00E5FF).withValues(alpha: 0.65))
            : null,
      ),
      child: Row(
        children: [
          Icon(
            syncing ? Icons.sync_rounded : Icons.link_rounded,
            color: const Color(0xFF00E5FF),
            size: 14,
          ),
          const SizedBox(width: 6),
          Text(
            syncing
                ? VrJoystickTranslationConstants.childRoleSyncingBannerTitle
                : VrJoystickTranslationConstants.childRoleBannerTitle,
            style: const TextStyle(
              color: Color(0xFF00E5FF),
              fontSize: 9,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${VrJoystickTranslationConstants.childRoleParentPrefix}$_targetDescription',
              style: const TextStyle(color: Colors.white54, fontSize: 9),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectionPill() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: _showIpConfigDialog,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _isConnected
                    ? const Color(0xFF10B981).withValues(alpha: 0.5)
                    : Colors.white12,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _showsBluetooth
                      ? Icons.bluetooth_rounded
                      : _isDockWifiExternalLink
                      ? (_isConnected
                            ? Icons.wifi_tethering_rounded
                            : Icons.portable_wifi_off_rounded)
                      : (_isConnected
                            ? Icons.wifi_rounded
                            : Icons.wifi_off_rounded),
                  color: _isConnected
                      ? const Color(0xFF10B981)
                      : const Color(0xFFFF9100),
                  size: 13,
                ),
                const SizedBox(width: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 110),
                  child: Text(
                    (_showsBluetooth || _isDockWifiExternalLink)
                        ? _externalConnectionLabel
                        : (_lastTarget?.host ??
                              (_ipController.text.isNotEmpty
                                  ? _ipController.text
                                  : VrJoystickTranslationConstants
                                        .configIpFallback)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 10),
                  ),
                ),
                const SizedBox(width: 2),
                const Icon(Icons.edit_rounded, color: Colors.white38, size: 11),
              ],
            ),
          ),
        ),
        const SizedBox(width: 6),
        ElevatedButton(
          onPressed: _isConnecting || !_hasConnectionTarget ? null : _connect,
          style: ElevatedButton.styleFrom(
            backgroundColor: _isConnected
                ? const Color(0xFF10B981)
                : const Color(0xFF00E5FF),
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            minimumSize: const Size(0, 30),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          child: Text(
            _primaryConnectButtonLabel,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 10.5,
              letterSpacing: 0.5,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildNesLayout() => ValueListenableBuilder<Uri?>(
    valueListenable: _castPreview,
    builder: (_, uri, _) => _buildNesControls(uri),
  );

  Widget _buildNesControls(Uri? castUri) => LayoutBuilder(
    builder: (context, constraints) {
      final epoch = _surfaceEpoch;
      bool accepts() =>
          _activeMode == RemoteControllerMode.nes &&
          _acceptsSurfaceInput(epoch);
      return Obx(() {
        _ui.controlsRevision.value;
        _ui.connectionRevision.value;
        return NesControllerLayout(
          key: ValueKey('${VrJoystickConstants.keyNesControlsPrefix}$epoch'),
          preview: castUri == null ? null : _castImagePanel(castUri),
          connected: _isConnected,
          onConnect: _isConnecting || !_hasConnectionTarget ? null : _connect,
          onSettings: _openSettings,
          captions: {
            VrJoystickConstants.actionKeyA:
                _hostActions[VrJoystickConstants.actionKeyA] ??
                VrJoystickTranslationConstants.nesCaptionA,
            VrJoystickConstants.actionKeyB:
                _hostActions[VrJoystickConstants.actionKeyX] ??
                VrJoystickTranslationConstants.nesCaptionB,
            VrJoystickConstants.nesKeyStart:
                _hostActions[VrJoystickConstants.actionKeyY] ??
                VrJoystickTranslationConstants.nesCaptionStart,
            VrJoystickConstants.nesKeySelect:
                _hostActions[VrJoystickConstants.actionKeyL] ??
                VrJoystickTranslationConstants.nesCaptionSelect,
            VrJoystickConstants.nesKeyHome:
                _hostActions[VrJoystickConstants.actionKeyB] ??
                VrJoystickTranslationConstants.nesCaptionHome,
          },
          pressed: {
            if (_btnAActive) VrJoystickConstants.actionKeyA,
            if (_btnXActive) VrJoystickConstants.actionKeyB,
            if (_btnYActive) VrJoystickConstants.nesKeyStart,
            if (_btnLActive) VrJoystickConstants.nesKeySelect,
            if (_btnBActive) VrJoystickConstants.nesKeyHome,
          },
          onDirection: (x, y) {
            if (!accepts()) return;
            _commitUi(() {
              _stickX = x;
              _stickY = y;
            }, telemetry: true);
            _sendState(force: true);
          },
          onButton: (button, down) {
            if (!accepts()) return;
            _commitUi(() {
              switch (button) {
                case VrJoystickConstants.actionKeyA:
                  _btnAActive = down;
                case VrJoystickConstants.actionKeyB:
                  _btnXActive = down;
                case VrJoystickConstants.nesKeyStart:
                  _btnYActive = down;
                case VrJoystickConstants.nesKeySelect:
                  _btnLActive = down;
                case VrJoystickConstants.nesKeyHome:
                  _btnBActive = down;
              }
            }, controls: true);
            if (down) _hapticClick();
            _sendState(force: true);
          },
        );
      });
    },
  );

  Widget _buildDrivingLayout() {
    final safeSize = MediaQuery.paddingOf(
      context,
    ).deflateSize(MediaQuery.sizeOf(context));
    final spacious = safeSize.width >= 760 && safeSize.height >= 400;
    final target = spacious ? 56.0 : 48.0;
    final gap = spacious ? 10.0 : 8.0;

    Widget control(
      String letter,
      String caption,
      bool active,
      VoidCallback onDown,
      VoidCallback onUp,
    ) => _buildButton(
      key: ValueKey('${VrJoystickConstants.keyJoystickButtonPrefix}$letter'),
      title: letter,
      subtitle: caption,
      icon: Icons.sports_motorsports_rounded,
      isActive: active,
      emphasizeTitle: true,
      colors: const [Color(0xFF20364D), Color(0xFF142135)],
      onDown: onDown,
      onUp: onUp,
    );

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          children: [
            SizedBox(
              height: target,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  IconButton(
                    tooltip:
                        VrJoystickTranslationConstants.tooltipExitController,
                    padding: EdgeInsets.zero,
                    constraints: BoxConstraints.tightFor(width: target),
                    icon: const Icon(Icons.arrow_back, color: Colors.white70),
                    onPressed: () => Sint.maybePop(),
                  ),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            VrJoystickTranslationConstants.drivingHeaderTitle,
                            style: TextStyle(
                              color: Color(0xFF00E5FF),
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                          Obx(() {
                            _ui.drivingRevision.value;
                            _ui.connectionRevision.value;
                            _ui.settingsRevision.value;
                            return _buildDrivingStatus();
                          }),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(width: gap),
                  Obx(() {
                    _ui.drivingRevision.value;
                    return TextButton(
                      onPressed: _toggleDrivingPause,
                      style: TextButton.styleFrom(
                        minimumSize: Size.square(target),
                      ),
                      child: Text(
                        _steering.state.paused
                            ? VrJoystickTranslationConstants
                                  .drivingButtonContinue
                            : VrJoystickTranslationConstants.drivingButtonPause,
                      ),
                    );
                  }),
                  SizedBox(width: gap),
                  Obx(() {
                    _ui.connectionRevision.value;
                    return TextButton(
                      onPressed: _isConnecting || !_hasConnectionTarget
                          ? null
                          : _connect,
                      style: TextButton.styleFrom(
                        minimumSize: Size.square(target),
                      ),
                      child: Text(_primaryConnectButtonLabel),
                    );
                  }),
                  SizedBox(width: gap),
                  IconButton(
                    tooltip:
                        VrJoystickTranslationConstants.tooltipSettingsAndMode,
                    padding: EdgeInsets.zero,
                    constraints: BoxConstraints.tightFor(width: target),
                    icon: const Icon(
                      Icons.settings_rounded,
                      color: Color(0xFF00E5FF),
                    ),
                    onPressed: _openSettings,
                  ),
                ],
              ),
            ),
            SizedBox(height: gap),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 3,
                    child: Obx(() {
                      _ui.controlsRevision.value;
                      return _buildButton(
                        key: const ValueKey(
                          VrJoystickConstants.keyDrivingBrakePedal,
                        ),
                        title: VrJoystickTranslationConstants.drivingBrakeTitle,
                        subtitle:
                            VrJoystickTranslationConstants.drivingBrakeSubtitle,
                        icon: Icons.arrow_downward_rounded,
                        emphasizeTitle: true,
                        isActive: _brakePedalHeld,
                        colors: const [Color(0xFFDD4848), Color(0xFF7E2547)],
                        onDown: () => _commitUi(
                          () => _brakePedalHeld = !_steering.state.paused,
                          controls: true,
                        ),
                        onUp: () => _commitUi(
                          () => _brakePedalHeld = false,
                          controls: true,
                        ),
                      );
                    }),
                  ),
                  SizedBox(width: gap),
                  Expanded(
                    flex: 4,
                    child: Column(
                      children: [
                        SizedBox(
                          height: target,
                          child: Obx(() {
                            _ui.controlsRevision.value;
                            return Row(
                              children: [
                                Expanded(
                                  child: control(
                                    VrJoystickConstants.actionKeyL,
                                    VrJoystickTranslationConstants
                                        .drivingViewMinus,
                                    _btnLActive,
                                    () => _commitUi(
                                      () => _btnLActive = true,
                                      controls: true,
                                    ),
                                    () => _commitUi(
                                      () => _btnLActive = false,
                                      controls: true,
                                    ),
                                  ),
                                ),
                                SizedBox(width: gap),
                                Expanded(
                                  child: control(
                                    VrJoystickConstants.actionKeyR,
                                    VrJoystickTranslationConstants
                                        .drivingViewPlus,
                                    _btnRActive,
                                    () => _commitUi(
                                      () => _btnRActive = true,
                                      controls: true,
                                    ),
                                    () => _commitUi(
                                      () => _btnRActive = false,
                                      controls: true,
                                    ),
                                  ),
                                ),
                              ],
                            );
                          }),
                        ),
                        Expanded(
                          child: ValueListenableBuilder<Uri?>(
                            valueListenable: _castPreview,
                            builder: (_, uri, child) =>
                                uri == null ? child! : _castImagePanel(uri),
                            child: Semantics(
                              label: VrJoystickTranslationConstants
                                  .drivingWheelSemantics,
                              child: IgnorePointer(
                                key: const ValueKey(
                                  VrJoystickConstants.keyDrivingWheel,
                                ),
                                child: Obx(() {
                                  _ui.drivingRevision.value;
                                  _ui.settingsRevision.value;
                                  return CustomPaint(
                                    painter: VrDrivingWheelPainter(
                                      angle:
                                          _steering.state.steering *
                                          _steering.rangeRadians,
                                      available: _steering.motionAvailable,
                                    ),
                                    child: const SizedBox.expand(),
                                  );
                                }),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          height: target,
                          width: double.infinity,
                          child: _buildButton(
                            key: const ValueKey(
                              VrJoystickConstants.keyJoystickRecenter,
                            ),
                            title: VrJoystickTranslationConstants
                                .drivingCenterWheelTitle,
                            subtitle: VrJoystickTranslationConstants
                                .drivingCenterWheelSubtitle,
                            icon: Icons.filter_center_focus_rounded,
                            isActive: false,
                            colors: const [
                              Color(0xFF1F5765),
                              Color(0xFF20364D),
                            ],
                            onDown: _centerSteering,
                            onUp: () {},
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: gap),
                  Expanded(
                    flex: 3,
                    child: Obx(() {
                      _ui.controlsRevision.value;
                      return _buildButton(
                        key: const ValueKey(
                          VrJoystickConstants.keyDrivingThrottlePedal,
                        ),
                        title:
                            VrJoystickTranslationConstants.drivingThrottleTitle,
                        subtitle: VrJoystickTranslationConstants
                            .drivingThrottleSubtitle,
                        icon: Icons.arrow_upward_rounded,
                        emphasizeTitle: true,
                        isActive: _throttlePedalHeld,
                        colors: const [Color(0xFF119D78), Color(0xFF096249)],
                        onDown: () => _commitUi(
                          () => _throttlePedalHeld = !_steering.state.paused,
                          controls: true,
                        ),
                        onUp: () => _commitUi(
                          () => _throttlePedalHeld = false,
                          controls: true,
                        ),
                      );
                    }),
                  ),
                ],
              ),
            ),
            SizedBox(height: gap),
            SizedBox(
              height: target,
              child: Obx(() {
                _ui.controlsRevision.value;
                return Row(
                  children: [
                    Expanded(
                      child: control(
                        VrJoystickConstants.actionKeyX,
                        _actionLabel(VrJoystickConstants.actionKeyX),
                        _btnXActive,
                        () {
                          _commitUi(
                            () {
                              _steering.setPaused(true);
                              _releaseInputs();
                              _surfaceEpoch++;
                            },
                            shell: true,
                            driving: true,
                            controls: true,
                          );
                          _pulseDrivingAction(reset: true);
                        },
                        () =>
                            _commitUi(() => _btnXActive = false, controls: true),
                      ),
                    ),
                    SizedBox(width: gap),
                    Expanded(
                      child: control(
                        VrJoystickConstants.actionKeyY,
                        _actionLabel(VrJoystickConstants.actionKeyY),
                        _btnYActive,
                        () =>
                            _commitUi(() => _btnYActive = true, controls: true),
                        () =>
                            _commitUi(() => _btnYActive = false, controls: true),
                      ),
                    ),
                    SizedBox(width: gap),
                    Expanded(
                      child: control(
                        VrJoystickConstants.actionKeyA,
                        VrJoystickTranslationConstants
                            .drivingPauseResumeCaption,
                        _btnAActive,
                        _toggleDrivingPause,
                        () {},
                      ),
                    ),
                    SizedBox(width: gap),
                    Expanded(
                      child: control(
                        VrJoystickConstants.actionKeyB,
                        _actionLabel(VrJoystickConstants.actionKeyB),
                        _btnBActive,
                        () => _commitUi(
                          () {
                            _steering.setPaused(true);
                            _releaseInputs();
                            _btnBActive = true;
                          },
                          driving: true,
                          controls: true,
                        ),
                        () =>
                            _commitUi(() => _btnBActive = false, controls: true),
                      ),
                    ),
                  ],
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  // ─── Modo Joystick Virtual Layout (1D-Style Symmetrical Yin-Yang Decks) ──

  Widget _buildJoystickLayout() {
    final driving = _activeMode == RemoteControllerMode.driving;
    final surfaceEpoch = _surfaceEpoch;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth <= 0 || constraints.maxHeight <= 0) {
          return const SizedBox.shrink();
        }
        final insets = _joystickSafeInsets(context);
        if (_joystickSize != constraints.biggest ||
            _joystickInsets != insets ||
            _deckLayout == null) {
          _joystickSize = constraints.biggest;
          _joystickInsets = insets;
          _deckLayout = Vr2dYinYangDeckLayout.fit(
            constraints.biggest,
            leftInset: insets.left,
            rightInset: insets.right,
            topInset: insets.top,
            bottomInset: insets.bottom,
          );
        }
        final deck = _deckLayout!;

        Widget yinYangPair({
          required Rect rect,
          required bool isLeftWing,
          required bool emphasized,
          VrYinYangCradleEdge cradleEdge = VrYinYangCradleEdge.none,
          Key? firstKey,
          required String firstTitle,
          required String firstSubtitle,
          required bool firstActive,
          required Color firstColor,
          required VoidCallback onFirstDown,
          required VoidCallback onFirstUp,
          Key? secondKey,
          required String secondTitle,
          required String secondSubtitle,
          required bool secondActive,
          required Color secondColor,
          required VoidCallback onSecondDown,
          required VoidCallback onSecondUp,
        }) {
          final enableStickIntent = !driving && (isLeftWing || !_rightLaser);
          final stickRect = isLeftWing
              ? deck.leftStickRect
              : deck.rightStickRect;
          final stickCenter = stickRect.center;
          final stickRadius = stickRect.shortestSide / 2.0;
          final stickController = isLeftWing
              ? _moveStickController
              : _lookStickController;

          void triggerDown(bool isFirst) {
            if (isFirst) {
              onFirstDown();
            } else {
              onSecondDown();
            }
          }

          void triggerUp(bool isFirst) {
            if (isFirst) {
              onFirstUp();
            } else {
              onSecondUp();
            }
          }

          return _exclusivePassthroughControl(
            VrYinYangButtonPair(
                width: rect.width,
                height: rect.height,
                emphasized: emphasized,
                cradleEdge: cradleEdge,
                firstKey:
                    firstKey ??
                    ValueKey(
                      '${VrJoystickConstants.keyJoystickButtonPrefix}$firstTitle',
                    ),
                firstPrimary: firstTitle,
                firstCaption: firstSubtitle,
                firstActive: firstActive,
                firstColor: firstColor,
                onFirstChanged: (down) {
                  if (!_acceptsSurfaceInput(surfaceEpoch)) return;
                  if (down) {
                    onFirstDown();
                    _hapticMedium();
                  } else {
                    onFirstUp();
                    _hapticLight();
                  }
                  _sendState();
                },
                secondKey:
                    secondKey ??
                    ValueKey(
                      '${VrJoystickConstants.keyJoystickButtonPrefix}$secondTitle',
                    ),
                secondPrimary: secondTitle,
                secondCaption: secondSubtitle,
                secondActive: secondActive,
                secondColor: secondColor,
                onSecondChanged: (down) {
                  if (!_acceptsSurfaceInput(surfaceEpoch)) return;
                  if (down) {
                    onSecondDown();
                    _hapticMedium();
                  } else {
                    onSecondUp();
                    _hapticLight();
                  }
                  _sendState();
                },
                onPointerDownIntercept: enableStickIntent
                    ? (isFirst, event, lobeCenterLocal) {
                        if (!_acceptsSurfaceInput(surfaceEpoch)) return;
                        final surfacePos = rect.topLeft + event.localPosition;
                        final labelInSurface = rect.topLeft + lobeCenterLocal;
                        _buttonDownGlobalPositions[event.pointer] =
                            event.position;
                        final action = _touchIntentArbiter.onButtonPointerDown(
                          pointerId: event.pointer,
                          isLeftWing: isLeftWing,
                          position: surfacePos,
                          buttonLabelPosition: labelInSurface,
                          stickCenter: stickCenter,
                          stickRadius: stickRadius,
                          timestampUs: _nowUs,
                          stickAlreadyActiveOnWing: stickController.isActive,
                        );
                        if (action == VrTouchIntentAction.fireButtonDown) {
                          triggerDown(isFirst);
                          _hapticMedium();
                          _sendState();
                        } else if (action == VrTouchIntentAction.defer) {
                          _buttonDeferTimers[event.pointer]?.cancel();
                          _buttonDeferTimers[event.pointer] = Timer(
                            Duration(
                              microseconds: _touchIntentArbiter.deferWindowUs,
                            ),
                            () {
                              _buttonDeferTimers.remove(event.pointer);
                              if (!_acceptsSurfaceInput(surfaceEpoch)) return;
                              final expired = _touchIntentArbiter
                                  .onDeferTimerExpired(event.pointer);
                              if (expired ==
                                  VrTouchIntentAction.fireButtonDown) {
                                triggerDown(isFirst);
                                _hapticMedium();
                                _sendState();
                              }
                            },
                          );
                        }
                      }
                    : null,
                onPointerMoveIntercept: enableStickIntent
                    ? (isFirst, event) {
                        if (!_acceptsSurfaceInput(surfaceEpoch)) return;
                        final surfacePos = rect.topLeft + event.localPosition;
                        final action = _touchIntentArbiter.onButtonPointerMove(
                          pointerId: event.pointer,
                          position: surfacePos,
                          timestampUs: _nowUs,
                          stickAlreadyActiveOnWing: stickController.isActive,
                        );
                        switch (action) {
                          case VrTouchIntentAction.handoffToStick:
                            _buttonDeferTimers.remove(event.pointer)?.cancel();
                            if (stickController.beginExternalDrag(
                              pointerId: event.pointer,
                              globalPosition: event.position,
                              anchorGlobalPosition:
                                  _buttonDownGlobalPositions[event.pointer],
                            )) {
                              _sendState(force: true);
                            }
                          case VrTouchIntentAction
                              .cancelButtonAndHandoffToStick:
                            _buttonDeferTimers.remove(event.pointer)?.cancel();
                            triggerUp(isFirst);
                            stickController.beginExternalDrag(
                              pointerId: event.pointer,
                              globalPosition: event.position,
                              anchorGlobalPosition:
                                  _buttonDownGlobalPositions[event.pointer],
                            );
                            _sendState(force: true);
                          case VrTouchIntentAction.continueStickHandoff:
                            stickController.updateExternalDrag(
                              pointerId: event.pointer,
                              globalPosition: event.position,
                            );
                          case VrTouchIntentAction.fireButtonDown:
                            _buttonDeferTimers.remove(event.pointer)?.cancel();
                            triggerDown(isFirst);
                            _hapticMedium();
                            _sendState();
                          case VrTouchIntentAction.defer:
                          case VrTouchIntentAction.quickTapButton:
                          case VrTouchIntentAction.releaseButton:
                          case VrTouchIntentAction.releaseStickHandoff:
                          case VrTouchIntentAction.none:
                            break;
                        }
                      }
                    : null,
                onPointerEndIntercept: enableStickIntent
                    ? (isFirst, event, {required bool cancelled}) {
                        _buttonDeferTimers.remove(event.pointer)?.cancel();
                        _buttonDownGlobalPositions.remove(event.pointer);
                        final action = _touchIntentArbiter.onButtonPointerEnd(
                          event.pointer,
                          cancelled: cancelled,
                        );
                        if (!_acceptsSurfaceInput(surfaceEpoch)) {
                          if (action ==
                              VrTouchIntentAction.releaseStickHandoff) {
                            stickController.endExternalDrag(
                              pointerId: event.pointer,
                            );
                          }
                          return;
                        }
                        switch (action) {
                          case VrTouchIntentAction.quickTapButton:
                            triggerDown(isFirst);
                            _hapticMedium();
                            _sendState(force: true);
                            triggerUp(isFirst);
                            _sendState(force: true);
                          case VrTouchIntentAction.releaseButton:
                            triggerUp(isFirst);
                            _hapticLight();
                            _sendState();
                          case VrTouchIntentAction.releaseStickHandoff:
                            stickController.endExternalDrag(
                              pointerId: event.pointer,
                            );
                          case VrTouchIntentAction.defer:
                          case VrTouchIntentAction.fireButtonDown:
                          case VrTouchIntentAction.handoffToStick:
                          case VrTouchIntentAction
                              .cancelButtonAndHandoffToStick:
                          case VrTouchIntentAction.continueStickHandoff:
                          case VrTouchIntentAction.none:
                            break;
                        }
                      }
                    : null,
              ),
          );
        }

        Widget stickCaptureHalo(Rect baseRect, bool movement) {
          final deckBounds = movement ? deck.leftDeck : deck.rightDeck;
          final rect = Rect.fromLTRB(
            math.max(deckBounds.left + 2, baseRect.left - 18.0),
            math.max(deckBounds.top + 2, baseRect.top - 16.0),
            math.min(deckBounds.right - 2, baseRect.right + 18.0),
            math.min(deckBounds.bottom - 2, baseRect.bottom + 16.0),
          );
          final stickController = movement
              ? _moveStickController
              : _lookStickController;
          return Positioned.fromRect(
            rect: rect,
            child: _exclusivePassthroughControl(
              ClipOval(
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (event) {
                    if (!_acceptsSurfaceInput(surfaceEpoch)) return;
                    if (stickController.isActive) return;
                    if (stickController.beginExternalDrag(
                      pointerId: event.pointer,
                      globalPosition: event.position,
                      anchorGlobalPosition: event.position,
                    )) {
                      _stickHaloActiveWings[event.pointer] = movement;
                      _sendState(force: true);
                    }
                  },
                  onPointerMove: (event) {
                    if (_stickHaloActiveWings[event.pointer] != movement) {
                      return;
                    }
                    stickController.updateExternalDrag(
                      pointerId: event.pointer,
                      globalPosition: event.position,
                    );
                  },
                  onPointerUp: (event) {
                    if (_stickHaloActiveWings.remove(event.pointer) !=
                        movement) {
                      return;
                    }
                    stickController.endExternalDrag(pointerId: event.pointer);
                  },
                  onPointerCancel: (event) {
                    if (_stickHaloActiveWings.remove(event.pointer) !=
                        movement) {
                      return;
                    }
                    stickController.endExternalDrag(pointerId: event.pointer);
                  },
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          );
        }

        Widget stick(Rect rect, bool movement) {
          return Positioned.fromRect(
            rect: rect,
            child: ClipOval(
              child: Obx(() {
                _ui.controlsRevision.value;
                _ui.settingsRevision.value;
                return VirtualThumbstick(
                  key: ValueKey(
                    movement
                        ? VrJoystickConstants.keyJoystickMoveStick
                        : VrJoystickConstants.keyJoystickLookStick,
                  ),
                  controller: movement
                      ? _moveStickController
                      : _lookStickController,
                  size: rect.width,
                  knobRadius: rect.width * .195,
                  centerLabel: movement
                      ? (_turboLocked ? 'TURBO ⚡' : 'MOVER')
                      : 'MIRAR',
                  // The radial response applies one continuous deadzone.
                  deadzone: 0,
                  horizontalEnabled: movement || _horizontalLookEnabled,
                  accentColor: movement
                      ? (_turboLocked
                            ? const Color(0xFFF59E0B)
                            : const Color(0xFF00E5FF))
                      : const Color(0xFF818CF8),
                  hapticsEnabled: _hapticsEnabled,
                  dynamicTouchOrigin: _dynamicTouchOriginEnabled,
                  enableCardinalDetents: _cardinalDetentsEnabled,
                  isAutoWalkLocked:
                      movement && _leftAutoWalkController.isAutoWalkLocked,
                  enableRimDpad: movement && !driving,
                  onDpadChanged: movement
                      ? (dx, dy) {
                          if (!_acceptsSurfaceInput(surfaceEpoch)) return;
                          _dpadX = dx;
                          _dpadY = dy;
                          _sendState(force: true);
                        }
                      : null,
                  onPressed: (pressed) {
                    if (!_acceptsSurfaceInput(surfaceEpoch)) return;
                    final nowUs = _nowUs;
                    if (movement) {
                      if (pressed) {
                        final doubleTapped = _leftAutoWalkController
                            .onPointerDown(nowUs);
                        if (doubleTapped) {
                          // Double-tap on MOVER toggles Turbo (ZL) ON/OFF so
                          // shoulder/face buttons stay free for richer actions.
                          _commitUi(
                            () => _turboLocked = !_turboLocked,
                            controls: true,
                          );
                          _hapticDoublePulse();
                          _pulseStickClick();
                        }
                        if (!_leftAutoWalkController.isAutoWalkLocked) {
                          _moveAtEdge = false;
                          _moveResponse.reset();
                        }
                        _updateJoystick(nowUs: nowUs);
                        _sendState(force: true);
                      }
                    } else {
                      _lookStickHeld = pressed;
                      if (pressed) {
                        _inertialTrackballController.onTouchDown(nowUs);
                        final doubleTapped = _rightStickClickDetector
                            .onPointerDown(nowUs);
                        if (doubleTapped) {
                          if (!driving) {
                            // Double-tap on MIRAR toggles straight into Laser mode.
                            _hapticDoublePulse();
                            _selectRightControl(true);
                            return;
                          }
                          _pulseStickClick();
                        }
                      }
                      _motionLook.setActive(
                        pressed && _motionLookEnabled,
                        nowUs,
                      );
                      if (!pressed) _lookResponse.reset();
                      _updateJoystick(nowUs: nowUs);
                      _sendState(force: true);
                    }
                  },
                  onChanged: (x, y) {
                    if (!_acceptsSurfaceInput(surfaceEpoch)) return;
                    final nowUs = _nowUs;
                    if (movement) {
                      final justLocked = _leftAutoWalkController.onStickChanged(
                        x,
                        y,
                        timestampUs: nowUs,
                        autoWalkEnabled: _autoWalkLockEnabled,
                      );
                      if (justLocked) {
                        _hapticMedium();
                      }
                      final radiusSquared = x * x + y * y;
                      _moveAtEdge =
                          _leftAutoWalkController.isAutoWalkLocked ||
                          (radiusSquared.isFinite &&
                              radiusSquared >=
                                  (_moveAtEdge ? .84 * .84 : .92 * .92));
                      _moveResponse.setInput(x, y);
                    } else {
                      _rawLookX = _horizontalLookEnabled ? x : 0.0;
                      _rawLookY = y;
                      _rightStickClickDetector.onStickChanged(
                        x,
                        y,
                        timestampUs: nowUs,
                        autoWalkEnabled: false,
                      );
                      if (_rightStickLookMode ==
                          VrRightStickLookMode.inertialTrackball) {
                        _inertialTrackballController.onTouchMove(
                          _rawLookX,
                          _rawLookY,
                          timestampUs: nowUs,
                        );
                      }
                      _lookResponse.setInput(_rawLookX, _rawLookY);
                    }
                    _updateJoystick(nowUs: nowUs);
                    _sendState();
                  },
                  onRelease: () {
                    if (!_acceptsSurfaceInput(surfaceEpoch)) return;
                    final nowUs = _nowUs;
                    if (movement) {
                      final locked = _leftAutoWalkController.onPointerUp(
                        nowUs,
                        autoWalkEnabled: _autoWalkLockEnabled,
                      );
                      if (locked) {
                        _commitUi(() {
                          _moveAtEdge = true;
                          _moveResponse.setInput(0.0, 1.0);
                        }, controls: true);
                      } else {
                        _moveAtEdge = false;
                        _moveResponse.reset();
                      }
                    } else {
                      _rightStickClickDetector.onPointerUp(
                        nowUs,
                        autoWalkEnabled: false,
                      );
                      _rawLookX = 0.0;
                      _rawLookY = 0.0;
                      _lookResponse.reset();
                      _lookStickHeld = false;
                      _motionLook.setActive(false, nowUs);
                      if (_rightStickLookMode ==
                          VrRightStickLookMode.inertialTrackball) {
                        _inertialTrackballController.onTouchUp();
                      } else {
                        _flickStickController.reset();
                      }
                    }
                    _updateJoystick(nowUs: nowUs);
                    _sendState(force: true);
                  },
                );
              }),
            ),
          );
        }

        Widget deckShell({
          required Key key,
          required Rect rect,
          required Rect stickRect,
          required Color accent,
          required bool highlighted,
        }) {
          final stickCenterLocal = stickRect.center - rect.topLeft;
          final collarRadius = stickRect.shortestSide * 0.5 + 4.5;
          return Positioned.fromRect(
            rect: rect,
            child: IgnorePointer(
              child: AnimatedContainer(
                key: key,
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOut,
                decoration: BoxDecoration(
                  color: highlighted
                      ? const Color(0x9A0B1429)
                      : const Color(0x80080D1B),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: highlighted
                        ? accent.withValues(alpha: 0.88)
                        : accent.withValues(alpha: 0.44),
                    width: highlighted ? 1.8 : 1.35,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: accent.withValues(alpha: highlighted ? 0.18 : 0.08),
                      blurRadius: 16,
                    ),
                  ],
                ),
                child: CustomPaint(
                  painter: _DeckStickCollarPainter(
                    center: stickCenterLocal,
                    radius: collarRadius,
                    accent: accent,
                    highlighted: highlighted,
                  ),
                ),
              ),
            ),
          );
        }

        final moveActive = _moveStickController.isActive;
        final lookActive = _lookStickController.isActive || _lookStickHeld;

        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (event) {
            if (!_acceptsSurfaceInput(surfaceEpoch)) return;
            if (!_canControlPassthrough) return;
            if (_exclusiveControlPointers.contains(event.pointer)) return;
            final normX = event.localPosition.dx / constraints.maxWidth;
            final normY = event.localPosition.dy / constraints.maxHeight;
            final previousMix = _passthroughGesture.passthroughMix;
            final changed = _passthroughGesture.onPointerDown(
              pointerId: event.pointer,
              normX: normX,
              normY: normY,
              timestampUs: _nowUs,
            );
            if (changed) {
              _sendGesturePassthroughChange(previousMix);
              _lastPassthroughHapticBucket =
                  (_passthroughGesture.passthroughMix * 4).round();
              _hapticLight();
              _commitUi(() {}, passthrough: true);
            }
          },
          onPointerMove: (event) {
            if (!_acceptsSurfaceInput(surfaceEpoch)) return;
            if (!_canControlPassthrough) return;
            if (_exclusiveControlPointers.contains(event.pointer)) return;
            final normX = event.localPosition.dx / constraints.maxWidth;
            final normY = event.localPosition.dy / constraints.maxHeight;
            final previousMix = _passthroughGesture.passthroughMix;
            final changed = _passthroughGesture.onPointerMove(
              pointerId: event.pointer,
              normX: normX,
              normY: normY,
              timestampUs: _nowUs,
            );
            if (changed) {
              _sendGesturePassthroughChange(previousMix);
              final bucket = (_passthroughGesture.passthroughMix * 4).round();
              if (bucket != _lastPassthroughHapticBucket) {
                _lastPassthroughHapticBucket = bucket;
                _hapticClick();
              }
              _commitUi(() {}, passthrough: true);
              _sendState();
            }
          },
          onPointerUp: (event) {
            if (_exclusiveControlPointers.remove(event.pointer)) return;
            final previousMix = _passthroughGesture.passthroughMix;
            final changed = _passthroughGesture.onPointerUpOrCancel(
              pointerId: event.pointer,
              timestampUs: _nowUs,
            );
            if (changed && mounted) {
              _sendGesturePassthroughChange(previousMix);
              _hapticMedium();
              _commitUi(() {}, passthrough: true);
              _sendState(force: true);
            }
          },
          onPointerCancel: (event) {
            if (_exclusiveControlPointers.remove(event.pointer)) return;
            final previousMix = _passthroughGesture.passthroughMix;
            final changed = _passthroughGesture.onPointerUpOrCancel(
              pointerId: event.pointer,
              timestampUs: _nowUs,
            );
            if (changed && mounted) {
              _sendGesturePassthroughChange(previousMix);
              _commitUi(() {}, passthrough: true);
              _sendState(force: true);
            }
          },
          child: Stack(
            key: const ValueKey(VrJoystickConstants.keyJoystickSurface),
            children: [
              // 1D-style dark-obsidian glass shells for Left Deck, Right Deck & Center
              deckShell(
                key: const ValueKey('joystick_deck_left'),
                rect: deck.leftDeck,
                stickRect: deck.leftStickRect,
                accent: const Color(0xFF00E5FF),
                highlighted: lookActive && !moveActive,
              ),
              deckShell(
                key: const ValueKey('joystick_deck_right'),
                rect: deck.rightDeck,
                stickRect: deck.rightStickRect,
                accent: const Color(0xFF818CF8),
                highlighted: moveActive && !lookActive,
              ),
              Positioned.fromRect(
                rect: deck.centerPanel,
                child: IgnorePointer(
                  child: Obx(() {
                    _ui.controlsRevision.value;
                    return DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xFF0A1020),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color:
                              (_btnGripActive
                                      ? const Color(0xFFFF9100)
                                      : const Color(0xFF00E5FF))
                                  .withValues(alpha: .30),
                        ),
                      ),
                    );
                  }),
                ),
              ),
              // Expanded stick-capture halos inside each deck
              if (!driving) stickCaptureHalo(deck.leftStickRect, true),
              if (!driving && !_rightLaser)
                stickCaptureHalo(deck.rightStickRect, false),
              // TOP SHOULDERS (1D symmetry): L on Left Deck, R on Right Deck
              Positioned.fromRect(
                rect: deck.leftShoulderRect,
                child: _exclusivePassthroughControl(
                  Obx(() {
                    _ui.controlsRevision.value;
                    return VrDeckShoulderPill(
                      buttonKey: const ValueKey(
                        '${VrJoystickConstants.keyJoystickButtonPrefix}${VrJoystickConstants.actionKeyL}',
                      ),
                      title: VrJoystickConstants.actionKeyL,
                      subtitle: _actionLabel(VrJoystickConstants.actionKeyL),
                      leadingIcon: Icons.keyboard_alt_outlined,
                      active: _btnLActive,
                      accent: const Color(0xFF38BDF8),
                      onChanged: (down) {
                        if (!_acceptsSurfaceInput(surfaceEpoch)) return;
                        _commitUi(
                          () => _btnLActive =
                              down && (!driving || !_steering.state.paused),
                          controls: true,
                        );
                        if (down) {
                          _hapticMedium();
                        } else {
                          _hapticLight();
                        }
                        _sendState();
                      },
                    );
                  }),
                ),
              ),
              Positioned.fromRect(
                rect: deck.rightShoulderRect,
                child: _exclusivePassthroughControl(
                  Obx(() {
                    _ui.controlsRevision.value;
                    return VrDeckShoulderPill(
                      buttonKey: const ValueKey(
                        '${VrJoystickConstants.keyJoystickButtonPrefix}${VrJoystickConstants.actionKeyR}',
                      ),
                      title: VrJoystickConstants.actionKeyR,
                      subtitle: _actionLabel(VrJoystickConstants.actionKeyR),
                      leadingIcon: Icons.menu_rounded,
                      active: _btnRActive,
                      accent: const Color(0xFF818CF8),
                      onChanged: (down) {
                        if (!_acceptsSurfaceInput(surfaceEpoch)) return;
                        _commitUi(
                          () => _btnRActive =
                              down && (!driving || !_steering.state.paused),
                          controls: true,
                        );
                        if (down) {
                          _hapticMedium();
                        } else {
                          _hapticLight();
                        }
                        _sendState();
                      },
                    );
                  }),
                ),
              ),
              // LEFT DECK (1D layout): Top L -> X/Y above -> MOVER Stick -> A/B below
              Positioned.fromRect(
                rect: deck.leftTopPairRect,
                child: Obx(() {
                  _ui.controlsRevision.value;
                  return yinYangPair(
                    rect: deck.leftTopPairRect,
                    isLeftWing: true,
                    emphasized: lookActive && !moveActive,
                    cradleEdge: VrYinYangCradleEdge.bottom,
                    firstTitle: VrJoystickConstants.actionKeyX,
                    firstSubtitle: _actionLabel(VrJoystickConstants.actionKeyX),
                    firstActive: _btnXActive,
                    firstColor: const Color(0xFF60A5FA),
                    onFirstDown: () {
                      if (driving) {
                        _commitUi(
                          () {
                            _steering.setPaused(true);
                            _releaseInputs();
                            _surfaceEpoch++;
                          },
                          shell: true,
                          driving: true,
                          controls: true,
                        );
                        _pulseDrivingAction(reset: true);
                      } else {
                        _commitUi(() => _btnXActive = true, controls: true);
                      }
                    },
                    onFirstUp: () =>
                        _commitUi(() => _btnXActive = false, controls: true),
                    secondTitle: VrJoystickConstants.actionKeyY,
                    secondSubtitle: _actionLabel(
                      VrJoystickConstants.actionKeyY,
                    ),
                    secondActive: _btnYActive,
                    secondColor: const Color(0xFFFBBF24),
                    onSecondDown: () =>
                        _commitUi(() => _btnYActive = true, controls: true),
                    onSecondUp: () =>
                        _commitUi(() => _btnYActive = false, controls: true),
                  );
                }),
              ),
              Positioned.fromRect(
                rect: deck.leftBottomPairRect,
                child: Obx(() {
                  _ui.controlsRevision.value;
                  return yinYangPair(
                    rect: deck.leftBottomPairRect,
                    isLeftWing: true,
                    emphasized: lookActive && !moveActive,
                    cradleEdge: VrYinYangCradleEdge.top,
                    firstKey: const ValueKey(
                      '${VrJoystickConstants.keyJoystickButtonPrefix}left_${VrJoystickConstants.actionKeyA}',
                    ),
                    firstTitle: VrJoystickConstants.actionKeyA,
                    firstSubtitle: _actionLabel(VrJoystickConstants.actionKeyA),
                    firstActive: _btnAActive,
                    firstColor: const Color(0xFF34D399),
                    onFirstDown: driving
                        ? _selectDrivingMenu
                        : () => _commitUi(
                            () => _btnAActive = true,
                            controls: true,
                          ),
                    onFirstUp: () =>
                        _commitUi(() => _btnAActive = false, controls: true),
                    secondKey: const ValueKey(
                      '${VrJoystickConstants.keyJoystickButtonPrefix}left_${VrJoystickConstants.actionKeyB}',
                    ),
                    secondTitle: VrJoystickConstants.actionKeyB,
                    secondSubtitle: _actionLabel(
                      VrJoystickConstants.actionKeyB,
                    ),
                    secondActive: _btnBActive,
                    secondColor: const Color(0xFFF87171),
                    onSecondDown: () => _commitUi(
                      () {
                        if (driving) {
                          _steering.setPaused(true);
                          _releaseInputs();
                        }
                        _btnBActive = true;
                      },
                      driving: driving,
                      controls: true,
                    ),
                    onSecondUp: () =>
                        _commitUi(() => _btnBActive = false, controls: true),
                  );
                }),
              ),
              // RIGHT DECK (1D layout): Top R -> X/Y above -> MIRAR/Láser Stick -> A/B below
              Positioned.fromRect(
                rect: deck.rightTopPairRect,
                child: Obx(() {
                  _ui.controlsRevision.value;
                  return yinYangPair(
                    rect: deck.rightTopPairRect,
                    isLeftWing: false,
                    emphasized: moveActive && !lookActive,
                    cradleEdge: VrYinYangCradleEdge.bottom,
                    firstKey: const ValueKey(
                      '${VrJoystickConstants.keyJoystickButtonPrefix}right_${VrJoystickConstants.actionKeyX}',
                    ),
                    firstTitle: VrJoystickConstants.actionKeyX,
                    firstSubtitle: _actionLabel(VrJoystickConstants.actionKeyX),
                    firstActive: _btnXActive,
                    firstColor: const Color(0xFF60A5FA),
                    onFirstDown: () {
                      if (driving) {
                        _commitUi(
                          () {
                            _steering.setPaused(true);
                            _releaseInputs();
                            _surfaceEpoch++;
                          },
                          shell: true,
                          driving: true,
                          controls: true,
                        );
                        _pulseDrivingAction(reset: true);
                      } else {
                        _commitUi(() => _btnXActive = true, controls: true);
                      }
                    },
                    onFirstUp: () =>
                        _commitUi(() => _btnXActive = false, controls: true),
                    secondKey: const ValueKey(
                      '${VrJoystickConstants.keyJoystickButtonPrefix}right_${VrJoystickConstants.actionKeyY}',
                    ),
                    secondTitle: VrJoystickConstants.actionKeyY,
                    secondSubtitle: _actionLabel(
                      VrJoystickConstants.actionKeyY,
                    ),
                    secondActive: _btnYActive,
                    secondColor: const Color(0xFFFBBF24),
                    onSecondDown: () =>
                        _commitUi(() => _btnYActive = true, controls: true),
                    onSecondUp: () =>
                        _commitUi(() => _btnYActive = false, controls: true),
                  );
                }),
              ),
              Positioned.fromRect(
                rect: deck.rightBottomPairRect,
                child: Obx(() {
                  _ui.controlsRevision.value;
                  return yinYangPair(
                    rect: deck.rightBottomPairRect,
                    isLeftWing: false,
                    emphasized: moveActive && !lookActive,
                    cradleEdge: VrYinYangCradleEdge.top,
                    firstTitle: VrJoystickConstants.actionKeyA,
                    firstSubtitle: _actionLabel(VrJoystickConstants.actionKeyA),
                    firstActive: _btnAActive,
                    firstColor: const Color(0xFF34D399),
                    onFirstDown: driving
                        ? _selectDrivingMenu
                        : () => _commitUi(
                            () => _btnAActive = true,
                            controls: true,
                          ),
                    onFirstUp: () =>
                        _commitUi(() => _btnAActive = false, controls: true),
                    secondTitle: VrJoystickConstants.actionKeyB,
                    secondSubtitle: _actionLabel(
                      VrJoystickConstants.actionKeyB,
                    ),
                    secondActive: _btnBActive,
                    secondColor: const Color(0xFFF87171),
                    onSecondDown: () => _commitUi(
                      () {
                        if (driving) {
                          _steering.setPaused(true);
                          _releaseInputs();
                        }
                        _btnBActive = true;
                      },
                      driving: driving,
                      controls: true,
                    ),
                    onSecondUp: () =>
                        _commitUi(() => _btnBActive = false, controls: true),
                  );
                }),
              ),
              // BIG EQUAL-SIZED LEFT (MOVER) & RIGHT (MIRAR / LASER) STICKS
              stick(deck.leftStickRect, true),
              if (_rightLaser)
                Positioned.fromRect(
                  rect: deck.rightStickRect,
                  child: ClipOval(
                    child: Obx(() {
                      _ui.laserRevision.value;
                      return _buildLaserSlidePad();
                    }),
                  ),
                )
              else
                stick(deck.rightStickRect, false),
              // CENTER COLUMN CHROME, RECENTER, PREVIEW / VISTA-LASER, STATUS
              Positioned(
                left: deck.centerPanel.left + 6,
                width: deck.centerPanel.width - 12,
                top: 0,
                height: math.max(20.0, deck.recenterRect.top - 4),
                child: Obx(() {
                  _ui.connectionRevision.value;
                  _ui.settingsRevision.value;
                  return _buildJoystickChrome();
                }),
              ),
              Positioned.fromRect(
                rect: deck.recenterRect,
                child: Obx(() {
                  _ui.controlsRevision.value;
                  return _buildButton(
                    key: const ValueKey(
                      VrJoystickConstants.keyJoystickRecenter,
                    ),
                    title: driving
                        ? VrJoystickTranslationConstants.drivingCenterWheelTitle
                        : VrJoystickTranslationConstants.joystickRecenterTitle,
                    subtitle: driving
                        ? VrJoystickTranslationConstants
                              .drivingCenterWheelLongSubtitle
                        : VrJoystickTranslationConstants
                              .joystickRecenterSubtitle,
                    icon: Icons.filter_center_focus_rounded,
                    isActive: _recenterTriggered,
                    colors: const [Color(0xFFE17815), Color(0xFFB43A77)],
                    onDown: driving ? _centerSteering : _recenterController,
                    onUp: () {},
                  );
                }),
              ),
              Positioned.fromRect(
                rect: deck.previewPanel,
                child: Obx(() {
                  _ui.connectionRevision.value;
                  _ui.settingsRevision.value;
                  return _buildJoystickCenter(
                    buttonHeight: math.max(40, deck.recenterRect.height),
                    buttonGap: deck.previewPanel.top - deck.recenterRect.bottom,
                  );
                }),
              ),
              Positioned(
                left: deck.centerPanel.left + 6,
                right: constraints.maxWidth - deck.centerPanel.right + 6,
                bottom: 0,
                height: deck.footerHeight,
                child: Obx(() {
                  _ui.connectionRevision.value;
                  _ui.controlsRevision.value;
                  _ui.drivingRevision.value;
                  _ui.settingsRevision.value;
                  return driving
                      ? _buildDrivingStatus()
                      : _buildJoystickStatus();
                }),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: Obx(() {
                    _ui.passthroughRevision.value;
                    _ui.connectionRevision.value;
                    if (!_canControlPassthrough ||
                        _pendingPassthroughMix != null ||
                        (!_passthroughGesture.isGestureActive &&
                            _reportedPassthroughMix <= .01)) {
                      return const SizedBox.shrink();
                    }
                    return CustomPaint(
                      key: const ValueKey(
                        VrJoystickConstants.keyPassthroughCurtainOverlay,
                      ),
                      painter: VrPassthroughCurtainOverlayPainter(
                        mode: _passthroughGesture.mode,
                        passthroughMix: _reportedPassthroughMix,
                        spread: _passthroughGesture.currentSpread,
                        leftThumbNormX: _passthroughGesture.leftThumbNormX,
                        rightThumbNormX: _passthroughGesture.rightThumbNormX,
                      ),
                    );
                  }),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _castImagePanel(Uri uri) => Stack(
    fit: StackFit.expand,
    children: [
      VrCastPreview(uri: uri),
      Align(
        alignment: Alignment.topRight,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: VrJoystickTranslationConstants.castProjectTooltip,
              onPressed: () => _projectCast(uri),
              icon: const Icon(Icons.connected_tv, size: 18),
              visualDensity: VisualDensity.compact,
              style: IconButton.styleFrom(
                backgroundColor: Colors.black54,
                foregroundColor: Colors.white,
              ),
            ),
            IconButton(
              tooltip: VrJoystickTranslationConstants.castClosePreviewTooltip,
              onPressed: () {
                _castAutoEnabled = false;
                _castPreview.value = null;
              },
              icon: const Icon(Icons.close, size: 18),
              visualDensity: VisualDensity.compact,
              style: IconButton.styleFrom(
                backgroundColor: Colors.black54,
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _buildJoystickCenter({
    required double buttonHeight,
    required double buttonGap,
  }) => LayoutBuilder(
    key: const ValueKey(VrJoystickConstants.keyControllerCenterPanel),
    builder: (context, constraints) => ValueListenableBuilder<Uri?>(
      valueListenable: _castPreview,
      builder: (context, uri, _) => Column(
        children: [
          if (constraints.maxHeight >= 150 &&
              _isConnected &&
              _linkQuality?.advisory != null &&
              _dismissedAdvisoryCode != _linkQuality!.advisory!.code) ...[
            _buildLinkAdvisoryBanner(_linkQuality!.advisory!),
            const SizedBox(height: 3),
          ],
          if (constraints.maxHeight >= 100)
            Expanded(
              child: uri == null
                  ? _buildCenterGuide()
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          VrCastPreview(
                            key: const ValueKey(
                              VrJoystickConstants.keyControllerCastPreview,
                            ),
                            uri: uri,
                          ),
                          Align(
                            alignment: Alignment.topRight,
                            child: IconButton(
                              key: const ValueKey(
                                VrJoystickConstants.keyControllerProjectCast,
                              ),
                              tooltip: VrJoystickTranslationConstants
                                  .castProjectTooltip,
                              onPressed: () => _projectCast(uri),
                              icon: const Icon(Icons.connected_tv, size: 20),
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.black54,
                                foregroundColor: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          if (constraints.maxHeight >= buttonHeight + 30 + buttonGap &&
              _canDisplayCastUi)
            SizedBox(
              height: 30,
              child: TextButton.icon(
                key: const ValueKey(
                  VrJoystickConstants.keyControllerCastToggle,
                ),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  minimumSize: Size.zero,
                ),
                onPressed: () {
                  if (uri == null) {
                    _openCast();
                  } else {
                    _castAutoEnabled = false;
                    _castPreview.value = null;
                  }
                },
                icon: Icon(uri == null ? Icons.cast : Icons.close, size: 14),
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    uri == null
                        ? VrJoystickTranslationConstants.castOpenPreviewButton
                        : VrJoystickTranslationConstants
                              .castClosePreviewTooltip,
                    style: const TextStyle(fontSize: 10),
                  ),
                ),
              ),
            ),
          if (constraints.maxHeight >= buttonHeight + 64 + buttonGap)
            _exclusivePassthroughControl(
              VrBreakthroughCurtainBar(
                passthroughMix: _reportedPassthroughMix,
                connected: _isConnected,
                synchronized: _hasEffectivePassthroughState,
                pending: _pendingPassthroughMix != null,
                spatialHudVisible: _spatialHudVisible,
                showSpatialHudToggle:
                    _deviceHasConcurrentCameras != false ||
                    (_linkQuality?.peerSupportsConcurrentCameras ?? false),
                onMixChanged: _setBreakthroughMix,
                onToggleMix: _toggleBreakthroughMix,
                onToggleSpatialHud: () => _toggleSpatialHud(),
              ),
            ),
          if (constraints.maxHeight >= buttonHeight + 92 + buttonGap) ...[
            const SizedBox(height: 3),
            _exclusivePassthroughControl(
              ListenableBuilder(
                listenable: _visionService,
                builder: (_, _) {
                  final active = _visionService.handDetectionEnabled;
                  final summary = _visionService.liveHandsStatusSummary;
                  final hasLock = _visionService.hasFreshMlHandSample &&
                      (_visionService.mlLeftHandConfidence > 0 ||
                          _visionService.mlRightHandConfidence > 0);
                  final accent = hasLock
                      ? const Color(0xFF10B981)
                      : (active
                            ? const Color(0xFF38BDF8)
                            : const Color(0xFF94A3B8));
                  return GestureDetector(
                    key: const ValueKey(
                      VrJoystickConstants.keyJoystickHandsToggle,
                    ),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => unawaited(_toggleJoystickHands()),
                    child: Container(
                      height:
                          constraints.maxHeight >=
                              buttonHeight + 146 + buttonGap
                          ? 44
                          : 20,
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      decoration: BoxDecoration(
                        color: active
                            ? accent.withValues(alpha: hasLock ? 0.22 : 0.14)
                            : const Color(0xFF0E172A),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: active
                              ? accent.withValues(alpha: 0.80)
                              : Colors.white24,
                          width: active ? 1.25 : 1.0,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            active
                                ? Icons.pan_tool_rounded
                                : Icons.pan_tool_outlined,
                            size: 12,
                            color: accent,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              summary ?? 'Activar vMudras · Frontal',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: active ? Colors.white : Colors.white70,
                                fontSize: 9.0,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
          if (constraints.maxHeight >= buttonHeight + 30 + buttonGap)
            SizedBox(height: buttonGap),
          SizedBox(
            height: math.min(buttonHeight, constraints.maxHeight),
            child: Row(
              children: [
                for (final laser in [false, true]) ...[
                  if (laser) SizedBox(width: buttonGap),
                  Expanded(
                    child: Semantics(
                      selected: _rightLaser == laser,
                      child: TextButton.icon(
                        key: ValueKey(
                          laser
                              ? VrJoystickConstants.keyRightModeLaser
                              : VrJoystickConstants.keyRightModeView,
                        ),
                        onPressed: () => _selectRightControl(laser),
                        icon: Icon(
                          laser
                              ? Icons.near_me_outlined
                              : Icons.swap_vert_rounded,
                          size: 17,
                        ),
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            laser
                                ? VrJoystickTranslationConstants.rightModeLaser
                                : VrJoystickTranslationConstants.rightModeView,
                          ),
                        ),
                        style: TextButton.styleFrom(
                          minimumSize: Size(0, buttonHeight),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          foregroundColor: _rightLaser == laser
                              ? const Color(0xFF080D1A)
                              : Colors.white70,
                          backgroundColor: _rightLaser == laser
                              ? (laser
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFFFF9100))
                              : const Color(0xFF202A3B),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _buildCenterGuide() => FittedBox(
    fit: BoxFit.scaleDown,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_desktopBridge case final bridge? when bridge.stationConnected) ...[
          Container(
            key: const ValueKey('joystick_desktop_bridge_banner'),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFF00E676).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: const Color(0xFF00E676).withValues(alpha: 0.55),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  bridge.castOffloadedToDesktop
                      ? 'Vista en ${bridge.stationName ?? "PC Dock Station"} · Joystick liberado'
                      : 'Puente activo · ${bridge.stationName ?? "PC Dock Station"}',
                  style: const TextStyle(
                    color: Color(0xFF69F0AE),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (bridge.activeDecisionSummary case final summary?)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      summary,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 9.5,
                      ),
                    ),
                  ),
                if (bridge.substituteGyroWithPcVision)
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Text(
                      'Orientación asistida por Webcam PC',
                      style: TextStyle(
                        color: Color(0xFF80D8FF),
                        fontSize: 9.0,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
        ],
        Text(
          _horizontalLookEnabled
              ? VrJoystickTranslationConstants.centerGuideWalkOnly
              : VrJoystickTranslationConstants.centerGuideWalkAndTurn,
          style: const TextStyle(
            color: Color(0xFF00E5FF),
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _horizontalLookEnabled
              ? VrJoystickTranslationConstants.centerGuideHorizontalLook
              : VrJoystickTranslationConstants.centerGuideEdgeTurn,
          style: const TextStyle(color: Colors.white60, fontSize: 10),
        ),
        const SizedBox(height: 10),
        Text(
          '${VrJoystickConstants.actionKeyA}${VrJoystickConstants.centerGuideBullet}${_actionLabel(VrJoystickConstants.actionKeyA)}${VrJoystickConstants.centerGuideSpacer}${VrJoystickConstants.actionKeyB}${VrJoystickConstants.centerGuideBullet}${_actionLabel(VrJoystickConstants.actionKeyB)}',
          style: const TextStyle(color: Colors.white, fontSize: 11),
        ),
        const SizedBox(height: 4),
        Text(
          '${VrJoystickConstants.actionKeyX}${VrJoystickConstants.centerGuideBullet}${_actionLabel(VrJoystickConstants.actionKeyX)}${VrJoystickConstants.centerGuideSpacer}${VrJoystickConstants.actionKeyY}${VrJoystickConstants.centerGuideBullet}${_actionLabel(VrJoystickConstants.actionKeyY)}',
          style: const TextStyle(color: Colors.white70, fontSize: 10),
        ),
        if (_hostActions.containsKey(VrJoystickConstants.actionKeyZL) ||
            _hostActions.containsKey(VrJoystickConstants.actionKeyZR)) ...[
          const SizedBox(height: 4),
          Text(
            [
              for (final key in const [
                VrJoystickConstants.actionKeyZL,
                VrJoystickConstants.actionKeyZR,
              ])
                if (_hostActions.containsKey(key))
                  '$key · ${_actionLabel(key)}',
            ].join(VrJoystickConstants.centerGuideSpacer),
            style: const TextStyle(color: Colors.white70, fontSize: 10),
          ),
        ],
      ],
    ),
  );

  Widget _buildJoystickChrome() => Material(
    type: MaterialType.transparency,
    child: SafeArea(
      left: false,
      right: false,
      bottom: false,
      child: Column(
        children: [
          Expanded(
            child: Row(
              children: [
                IconButton(
                  tooltip: VrJoystickTranslationConstants.tooltipExitController,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 28,
                    height: 28,
                  ),
                  style: IconButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(28, 28),
                  ),
                  icon: const Icon(
                    Icons.arrow_back,
                    size: 18,
                    color: Colors.white70,
                  ),
                  onPressed: () => Sint.maybePop(),
                ),
                const Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      VrJoystickTranslationConstants.appBar3DofTitle,
                      style: TextStyle(
                        color: Color(0xFF00E5FF),
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey(
                    VrJoystickConstants.keyJoystickMusicToggle,
                  ),
                  tooltip: 'Música Gigmeout',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 28,
                    height: 28,
                  ),
                  style: IconButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(28, 28),
                  ),
                  icon: const Icon(
                    Icons.headphones_rounded,
                    size: 17,
                    color: Color(0xFFF97316),
                  ),
                  onPressed: _sendMusicToggleCommand,
                ),
                IconButton(
                  tooltip:
                      VrJoystickTranslationConstants.tooltipSettingsAndMode,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 28,
                    height: 28,
                  ),
                  style: IconButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(28, 28),
                  ),
                  icon: const Icon(
                    Icons.settings_rounded,
                    size: 19,
                    color: Color(0xFF00E5FF),
                  ),
                  onPressed: _openSettings,
                ),
              ],
            ),
          ),
          Expanded(
            child: Row(
              children: [
                IconButton(
                  tooltip: VrJoystickTranslationConstants.tooltipConfigureVisor,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints.tightFor(
                    width: 28,
                    height: 28,
                  ),
                  icon: Icon(
                    _showsBluetooth
                        ? Icons.bluetooth_rounded
                        : _isDockWifiExternalLink
                        ? (_isConnected
                              ? Icons.wifi_tethering_rounded
                              : Icons.portable_wifi_off_rounded)
                        : (_isConnected ? Icons.wifi : Icons.wifi_off),
                    size: 17,
                    color: _isConnected ? Colors.greenAccent : Colors.amber,
                  ),
                  onPressed: _showIpConfigDialog,
                ),
                Expanded(
                  child: TextButton(
                    onPressed: _isConnecting || !_hasConnectionTarget
                        ? null
                        : _connect,
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF00E5FF),
                      disabledForegroundColor: Colors.white38,
                      padding: EdgeInsets.zero,
                      minimumSize: Size.zero,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _primaryConnectButtonLabel,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
                if (_isConnected && _linkQuality != null) ...[
                  const SizedBox(width: 4),
                  Container(
                    key: const ValueKey('controller_link_quality_badge'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1.5,
                    ),
                    decoration: BoxDecoration(
                      color: _linkQuality!.isUdpUpgraded
                          ? const Color(0xFF10B981).withValues(alpha: 0.18)
                          : const Color(0xFF00E5FF).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                        color: _linkQuality!.isUdpUpgraded
                            ? const Color(0xFF10B981).withValues(alpha: 0.65)
                            : const Color(0xFF00E5FF).withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      _linkQuality!.compactBadgeLabel,
                      style: TextStyle(
                        color: _linkQuality!.isUdpUpgraded
                            ? const Color(0xFF10B981)
                            : const Color(0xFF7DD3FC),
                        fontSize: 8.0,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _buildDrivingStatus() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        _motionCapability == VrMotionCapability.checking
            ? VrJoystickTranslationConstants.drivingStatusCheckingGyro
            : _steering.motionAvailable
            ? VrJoystickTranslationConstants.drivingStatusTurnPhone
            : VrJoystickTranslationConstants.drivingStatusNoGyro,
        style: TextStyle(
          color: _steering.motionAvailable
              ? const Color(0xFF10B981)
              : Colors.amber,
          fontSize: 11,
          fontWeight: FontWeight.bold,
        ),
      ),
      Text(
        _steering.state.paused
            ? VrJoystickTranslationConstants.drivingStatusPaused
            : _steering.motionAvailable
            ? VrJoystickTranslationConstants.drivingStatusTiltInstructions
            : VrJoystickTranslationConstants.drivingStatusPedalsOnly,
        style: const TextStyle(color: Colors.white70, fontSize: 10),
      ),
    ],
  );

  Widget _buildJoystickStatus() => IgnorePointer(
    child: LayoutBuilder(
      builder: (context, constraints) => FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: constraints.maxWidth,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _btnGripActive
                      ? VrJoystickTranslationConstants.statusGripActive
                      : _rightLaser
                      ? VrJoystickTranslationConstants.statusRightAimHoldGrip
                      : _horizontalLookEnabled
                      ? VrJoystickTranslationConstants
                            .statusRightViewVerticalAndTurn
                      : VrJoystickTranslationConstants
                            .statusRightViewVerticalOnly,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFF10B981), fontSize: 8),
                ),
                Text(
                  _status,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white60, fontSize: 9),
                ),
                if (_motionCapability != VrMotionCapability.available)
                  Text(
                    _motionCapability == VrMotionCapability.checking
                        ? VrJoystickTranslationConstants.gyroCheckingNotice
                        : VrJoystickTranslationConstants.gyroUnavailableNotice,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.amber, fontSize: 9),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _buildLaserSlidePad() {
    final surfaceEpoch = _surfaceEpoch;
    return LayoutBuilder(
      builder: (context, constraints) {
        final padWidth = constraints.maxWidth;
        final padHeight = constraints.maxHeight;
        final compact = padWidth < 220 || padHeight < 140;

        void handleTouch(Offset localPos) {
          final nx = ((localPos.dx - padWidth / 2) / (padWidth / 2)).clamp(
            -1.0,
            1.0,
          );
          final ny = ((localPos.dy - padHeight / 2) / (padHeight / 2)).clamp(
            -1.0,
            1.0,
          );
          _updateLaserSlide(nx, ny);
        }

        void startTouch(PointerDownEvent event) {
          if (!_acceptsSurfaceInput(surfaceEpoch)) return;
          if (_laserSlidePointer != null) return;
          _laserSlidePointer = event.pointer;
          _commitUi(() => _isLaserSlideActive = true, laser: true);
          if (_hapticsEnabled) HapticFeedback.selectionClick();
          handleTouch(event.localPosition);
          _gripHoldTimer?.cancel();
          _gripHoldTimer = Timer(const Duration(milliseconds: 280), () {
            if (_acceptsSurfaceInput(surfaceEpoch) && _isLaserSlideActive) {
              _commitUi(() => _btnGripActive = true, controls: true, laser: true);
              if (_hapticsEnabled) HapticFeedback.heavyImpact();
              _sendState();
            }
          });
        }

        void updateTouch(PointerMoveEvent event) {
          if (!_acceptsSurfaceInput(surfaceEpoch)) return;
          if (event.pointer != _laserSlidePointer) return;
          handleTouch(event.localPosition);
        }

        void endTouch(PointerEvent event) {
          if (!_acceptsSurfaceInput(surfaceEpoch)) return;
          if (event.pointer != _laserSlidePointer) return;
          _laserSlidePointer = null;
          _gripHoldTimer?.cancel();
          _gripHoldTimer = null;
          final hadGrip = _btnGripActive;
          _commitUi(() {
            _isLaserSlideActive = false;
            _btnGripActive = false;
            _angularVelocity.setZero();
          }, controls: true, laser: true);
          if (hadGrip && _hapticsEnabled) {
            HapticFeedback.mediumImpact();
          } else if (_hapticsEnabled) {
            HapticFeedback.lightImpact();
          }
          _sendState();
        }

        return Listener(
          key: const ValueKey(VrJoystickConstants.keyLaserSlidePad),
          behavior: HitTestBehavior.opaque,
          onPointerDown: startTouch,
          onPointerMove: updateTouch,
          onPointerUp: endTouch,
          onPointerCancel: endTouch,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onDoubleTap: () {
              if (!_acceptsSurfaceInput(surfaceEpoch)) return;
              _gripHoldTimer?.cancel();
              _gripHoldTimer = null;
              _btnGripActive = false;
              if (_activeMode == RemoteControllerMode.joystick && _rightLaser) {
                // Double-tap on the embedded Laser pad toggles cleanly back to MIRAR.
                _hapticDoublePulse();
                _selectRightControl(false);
                return;
              }
              _updateLaserSlide(0.0, 0.0);
              if (_hapticsEnabled) HapticFeedback.mediumImpact();
            },
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    const Color(0xFF101E2E).withValues(alpha: 0.85),
                    const Color(0xFF080D1A).withValues(alpha: 0.95),
                  ],
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: _btnGripActive
                      ? const Color(0xFFFF9100)
                      : (_isLaserSlideActive
                            ? const Color(0xFF10B981)
                            : const Color(0xFF10B981).withValues(alpha: 0.4)),
                  width: _btnGripActive
                      ? 2.5
                      : (_isLaserSlideActive ? 1.8 : 1.2),
                ),
                boxShadow: [
                  BoxShadow(
                    color:
                        (_btnGripActive
                                ? const Color(0xFFFF9100)
                                : const Color(0xFF10B981))
                            .withValues(
                              alpha: _btnGripActive
                                  ? 0.40
                                  : (_isLaserSlideActive ? 0.25 : 0.08),
                            ),
                    blurRadius: _btnGripActive
                        ? 20
                        : (_isLaserSlideActive ? 14 : 6),
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Stack(
                children: [
                  // Custom radar / 180° grid painter
                  Positioned.fill(
                    child: CustomPaint(
                      painter: VrLaserSlidePadPainter(
                        normX: _laserSlideNormX,
                        normY: _laserSlideNormY,
                        isActive: _isLaserSlideActive,
                        isGrip: _btnGripActive,
                      ),
                    ),
                  ),

                  // Center forward indicator
                  Positioned(
                    top: 5,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: _btnGripActive
                                ? const Color(0xFFFF9100).withValues(alpha: 0.5)
                                : const Color(
                                    0xFF10B981,
                                  ).withValues(alpha: 0.3),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _btnGripActive
                                  ? Icons.pan_tool_alt_rounded
                                  : Icons.radar_rounded,
                              size: 11,
                              color: _btnGripActive
                                  ? const Color(0xFFFF9100)
                                  : const Color(0xFF10B981),
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                _btnGripActive
                                    ? VrJoystickTranslationConstants
                                          .laserBadgeGripActive
                                    : (compact
                                          ? VrJoystickTranslationConstants
                                                .laserBadgeCompact
                                          : VrJoystickTranslationConstants
                                                .laserBadgeFrontal),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: _btnGripActive
                                      ? const Color(0xFFFF9100)
                                      : const Color(0xFF10B981),
                                  fontSize: 9.0,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 0.6,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // Bottom label
                  Positioned(
                    bottom: 5,
                    left: 0,
                    right: 0,
                    child: Center(
                      child: Text(
                        compact
                            ? (_btnGripActive
                                  ? VrJoystickTranslationConstants
                                        .laserBottomCompactGrip
                                  : VrJoystickTranslationConstants
                                        .laserBottomCompactSlide)
                            : _btnGripActive
                            ? VrJoystickTranslationConstants.laserBottomFullGrip
                            : (_isLaserSlideActive
                                  ? '${VrJoystickTranslationConstants.laserAimingPrefix}${(_laserSlideNormX * 90).toStringAsFixed(0)}${VrJoystickTranslationConstants.laserAimingDegreeComma}${(-_laserSlideNormY * 71).toStringAsFixed(0)}${VrJoystickTranslationConstants.laserAimingDegreeEnd}'
                                  : VrJoystickTranslationConstants
                                        .laserBottomFullIdle),
                        style: TextStyle(
                          color: _btnGripActive
                              ? const Color(0xFFFF9100)
                              : (_isLaserSlideActive
                                    ? const Color(0xFF10B981)
                                    : Colors.white60),
                          fontSize: 8.5,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildButton({
    Key? key,
    required String title,
    required String subtitle,
    required IconData icon,
    required bool isActive,
    required List<Color> colors,
    Color textColor = Colors.white,
    BorderRadius? borderRadius,
    bool emphasizeTitle = false,
    required VoidCallback onDown,
    required VoidCallback onUp,
  }) {
    final surfaceEpoch = _surfaceEpoch;
    return GestureDetector(
      key: key,
      onTapDown: (_) {
        if (!_acceptsSurfaceInput(surfaceEpoch)) return;
        onDown();
        _hapticMedium();
        _sendState();
      },
      onTapUp: (_) {
        if (!_acceptsSurfaceInput(surfaceEpoch)) return;
        onUp();
        _hapticLight();
        _sendState();
      },
      onTapCancel: () {
        if (!_acceptsSurfaceInput(surfaceEpoch)) return;
        onUp();
        _sendState();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 60),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: colors,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: borderRadius ?? BorderRadius.circular(14),
          border: isActive
              ? Border.all(color: Colors.white, width: 2.2)
              : Border.all(color: Colors.white12, width: 1.2),
          boxShadow: [
            BoxShadow(
              color: colors.first.withValues(alpha: isActive ? 0.65 : 0.28),
              blurRadius: isActive ? 16 : 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (!emphasizeTitle) ...[
                    Icon(icon, color: textColor, size: 22),
                    const SizedBox(height: 3),
                  ],
                  Text(
                    title,
                    style: TextStyle(
                      color: textColor,
                      fontWeight: FontWeight.w900,
                      fontSize: emphasizeTitle ? 32 : 13,
                      height: emphasizeTitle ? 1.05 : null,
                      letterSpacing: 0.8,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: textColor.withValues(alpha: 0.8),
                      fontSize: 9.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ─── Modo Puntero Láser 3DoF Layout (1 Mano + Tap/5s Clic + Long-Press Wordsphere) ───

  Widget _buildLaserPointerLayout() {
    return ValueListenableBuilder<Uri?>(
      valueListenable: _castPreview,
      builder: (context, castUri, _) {
        return Stack(
          fit: StackFit.expand,
          children: [
            ValueListenableBuilder<int>(
              valueListenable: _laserAimViewRevision,
              builder: (context, _, _) => Obx(() {
                _ui.laserRevision.value;
                _ui.wordsphereRevision.value;
                _ui.settingsRevision.value;
                final yawDeg = _laserYaw * (180.0 / math.pi);
                final pitchDeg = _laserPitch * (180.0 / math.pi);
                return VrLaserPointingView(
                  aimX: _laserStickX,
                  aimY: _laserStickY,
                  yawDegrees: yawDeg,
                  pitchDegrees: pitchDeg,
                  dwellProgress: _laserSteadyDwell.progress,
                  dwellRemainingSeconds: _laserSteadyDwell.remainingSeconds,
                  clickActive: _triggerActive || _btnAActive,
                  pointingReady: _laserInteractionReady,
                  activeSearchQuery: _activeSearchQuery,
                  previewWidget: castUri == null
                      ? null
                      : _castImagePanel(castUri),
                  onTapClick: _pulseLaserClick,
                  onLongPressSearch: _openWordsphereSearchSheet,
                  onPanAimDelta: _nudgeLaserAimByPan,
                  onPanAimEnd: () {},
                  onRecenter: _recenterController,
                  onReturnToJoystick: () =>
                      _selectMode(RemoteControllerMode.joystick),
                );
              }),
            ),
            Positioned.fill(
              child: Obx(() {
                _ui.wordsphereRevision.value;
                if (!_wordsphereSearchSheetVisible) {
                  return const SizedBox.shrink();
                }
                return VrWordsphereSearchSheet(
                  wordsphereController: _wordsphereController,
                  textController: _wordsphereTextController,
                  onQueryChanged: _onWordsphereQueryChanged,
                  onSubmitted: _submitWordsphereSearch,
                  onClose: _closeWordsphereSearchSheet,
                );
              }),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTelemetryBar() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTap: _activeMode == RemoteControllerMode.driving
          ? _centerSteering
          : _recenterController,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFF101528),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _isConnected
                          ? const Color(0xFF10B981)
                          : const Color(0xFFFF007F),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _status,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _isConnected
                            ? const Color(0xFF10B981)
                            : Colors.white70,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_isConnected && _linkQuality != null) ...[
              const SizedBox(width: 6),
              Container(
                key: const ValueKey('controller_link_quality_badge'),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: _linkQuality!.isUdpUpgraded
                      ? const Color(0xFF10B981).withValues(alpha: 0.18)
                      : const Color(0xFF00E5FF).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: _linkQuality!.isUdpUpgraded
                        ? const Color(0xFF10B981).withValues(alpha: 0.65)
                        : const Color(0xFF00E5FF).withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  _linkQuality!.compactBadgeLabel,
                  style: TextStyle(
                    color: _linkQuality!.isUdpUpgraded
                        ? const Color(0xFF10B981)
                        : const Color(0xFF7DD3FC),
                    fontSize: 8.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
            if (MediaQuery.sizeOf(context).width >= 740) ...[
              const SizedBox(width: 8),
              Text(
                '${VrJoystickTranslationConstants.telemetryNavPrefix}${_stickX.toStringAsFixed(1)}${VrJoystickTranslationConstants.telemetryCommaSpace}${_stickY.toStringAsFixed(1)}${VrJoystickTranslationConstants.telemetryVistaMiddle}${_lookX.toStringAsFixed(1)}${VrJoystickTranslationConstants.telemetryCommaSpace}${_lookY.toStringAsFixed(1)}${VrJoystickTranslationConstants.telemetryLaserMiddle}${_laserStickX.toStringAsFixed(1)}${VrJoystickTranslationConstants.telemetryCommaSpace}${_laserStickY.toStringAsFixed(1)}${VrJoystickTranslationConstants.telemetryEndParen}',
                style: const TextStyle(
                  color: Color(0xFF00E5FF),
                  fontSize: 8.5,
                  fontFamily: VrJoystickConstants.courierFontFamily,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLinkAdvisoryBanner(VrLinkPerformanceAdvisory advisory) {
    final isWarning = advisory.severity == VrLinkAdvisorySeverity.warning;
    final accent = isWarning
        ? const Color(0xFFFFB74D)
        : const Color(0xFF7DD3FC);
    return GestureDetector(
      key: const ValueKey('controller_link_advisory_banner'),
      onTap: () => _commitUi(() => _dismissedAdvisoryCode = advisory.code, connection: true),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: accent.withValues(alpha: 0.45)),
        ),
        child: Row(
          children: [
            Icon(
              isWarning ? Icons.speed_rounded : Icons.tips_and_updates_outlined,
              size: 12,
              color: accent,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                advisory.message,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: accent,
                  fontSize: 9,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.close_rounded, size: 12, color: accent),
          ],
        ),
      ),
    );
  }
}

/// Paints a sculpted circular collar bezel inside each 2D controller deck shell
/// so the giant `MOVER` / `MIRAR` thumbstick visually fuses with the concave
/// curved `X/Y` and `A/B` Yin-Yang button wings.
class _DeckStickCollarPainter extends CustomPainter {
  const _DeckStickCollarPainter({
    required this.center,
    required this.radius,
    required this.accent,
    required this.highlighted,
  });

  final Offset center;
  final double radius;
  final Color accent;
  final bool highlighted;

  @override
  void paint(Canvas canvas, Size size) {
    if (radius <= 8.0) return;
    final outerRect = Rect.fromCircle(center: center, radius: radius + 4.0);
    canvas.drawCircle(
      center,
      radius + 2.0,
      Paint()
        ..color = accent.withValues(alpha: highlighted ? 0.14 : 0.07)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.5,
    );
    canvas.drawArc(
      outerRect,
      -math.pi * 0.78,
      math.pi * 0.56,
      false,
      Paint()
        ..color = accent.withValues(alpha: highlighted ? 0.56 : 0.30)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawArc(
      outerRect,
      math.pi * 0.22,
      math.pi * 0.56,
      false,
      Paint()
        ..color = accent.withValues(alpha: highlighted ? 0.56 : 0.30)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _DeckStickCollarPainter oldDelegate) =>
      oldDelegate.center != center ||
      oldDelegate.radius != radius ||
      oldDelegate.accent != accent ||
      oldDelegate.highlighted != highlighted;
}
