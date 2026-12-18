import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vrlizate/vrlizate.dart';
import 'package:vrlizate_joystick/vrlizate_joystick.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    VrMiniControllerSettings.instance.resetForTesting();
  });

  group('VrMiniControllerMode.pointer (1 mano vertical @+C)', () {
    test('thumbstick drives head-relative 3D laser pointer and C+stick walks', () {
      final arbiter = VrInputArbiter();
      addTearDown(arbiter.dispose);
      final driver = VrGamepadDriver();
      arbiter.attachDriver(driver);

      final spatial = VrSpatialInputState();
      arbiter.addListener(spatial.handleEvent);

      final adapter = HardwareGamepadAdapter(
        driver: driver,
        configOverride: const VrMiniControllerConfig(
          mode: VrMiniControllerMode.pointer,
        ),
      );

      // 1. Deflecting stick aims 3D laser pointer (no walking).
      expect(
        adapter.debugHandleNativeEvent(
          const VrRawHardwareControllerEvent.motion(
            deviceName: 'VR BOX',
            axisX: 0.8,
            axisY: 0.5,
          ),
        ),
        isTrue,
      );
      expect(spatial.pointerActive, isTrue);
      expect(spatial.pointerSource, VrInputSource.gamepad);
      expect(spatial.moveX, 0.0);
      expect(spatial.moveY, 0.0);
      expect(adapter.mapper.laserX, closeTo(0.8 * 0.78, 1e-4));
      expect(adapter.mapper.laserY, closeTo(0.5 * 0.62, 1e-4));

      final pointerSnapshot = adapter.mapper.toRemoteControllerState();
      expect(pointerSnapshot.mode, RemoteControllerMode.laser);
      expect(pointerSnapshot.laserSlideActive, isTrue);
      expect(pointerSnapshot.pointerPoseReady, isTrue);
      expect(pointerSnapshot.controllerVisible, isTrue);
      expect(VrPhonePointerPolicy.isPointing(pointerSnapshot), isTrue);

      // 2. Holding C (KEYCODE_BUTTON_X = 99) shifts stick into walk+edgeTurn.
      adapter.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.key(
          keyCode: 99,
          pressed: true,
          keyLabel: 'KEYCODE_BUTTON_X',
        ),
      );
      expect(spatial.pointerActive, isFalse);
      expect(spatial.moveX, closeTo(0.8, 1e-4));
      expect(spatial.moveY, closeTo(0.5, 1e-4));
      expect(spatial.edgeTurnEnabled, isTrue);

      // 3. Releasing C switches back to pointer aiming cleanly.
      adapter.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.key(
          keyCode: 99,
          pressed: false,
          keyLabel: 'KEYCODE_BUTTON_X',
        ),
      );
      expect(spatial.moveX, 0.0);
      expect(spatial.moveY, 0.0);
      expect(spatial.pointerActive, isTrue);

      // 4. Centering stick deactivates pointer.
      adapter.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.motion(axisX: 0.05, axisY: -0.04),
      );
      expect(spatial.pointerActive, isFalse);
    });

    test('upper trigger confirms, lower trigger backs, and swapTriggers flips them', () {
      final arbiter = VrInputArbiter();
      addTearDown(arbiter.dispose);
      final driver = VrGamepadDriver();
      arbiter.attachDriver(driver);

      final events = <(VrInputType, VrGamepadButton?, bool)>[];
      arbiter.addListener((e) {
        events.add((
          e.type,
          e.data?[VrGamepadDriver.buttonKey] as VrGamepadButton?,
          e.active,
        ));
      });

      final normal = HardwareGamepadAdapter(
        driver: driver,
        configOverride: const VrMiniControllerConfig(
          mode: VrMiniControllerMode.pointer,
          swapTriggers: false,
        ),
      );

      // R1 (103) -> upper trigger -> r2 primary trigger
      normal.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.key(keyCode: 103, pressed: true),
      );
      // L1 (102) -> lower trigger -> b (Back / Hold-Home)
      normal.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.key(keyCode: 102, pressed: true),
      );

      expect(events[0], (VrInputType.trigger, VrGamepadButton.r2, true));
      expect(events[1], (VrInputType.back, VrGamepadButton.b, true));

      events.clear();
      final swapped = HardwareGamepadAdapter(
        driver: driver,
        configOverride: const VrMiniControllerConfig(
          mode: VrMiniControllerMode.pointer,
          swapTriggers: true,
        ),
      );
      swapped.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.key(keyCode: 103, pressed: true),
      );
      swapped.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.key(keyCode: 102, pressed: true),
      );
      expect(events[0], (VrInputType.back, VrGamepadButton.b, true));
      expect(events[1], (VrInputType.trigger, VrGamepadButton.r2, true));
    });
  });

  group('VrMiniControllerMode.retroGamepad (2 manos horizontal)', () {
    test('left stick walks + drives D-Pad and right diamond maps A/B/X/Y + L/R', () {
      final arbiter = VrInputArbiter();
      addTearDown(arbiter.dispose);
      final driver = VrGamepadDriver();
      arbiter.attachDriver(driver);

      final spatial = VrSpatialInputState();
      arbiter.addListener(spatial.handleEvent);

      final adapter = HardwareGamepadAdapter(
        driver: driver,
        configOverride: const VrMiniControllerConfig(
          mode: VrMiniControllerMode.retroGamepad,
          rotateStick90Ccw: false,
        ),
      );

      adapter.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.motion(
          deviceName: 'VRPARK Y1',
          axisX: -0.9,
          axisY: 0.7,
        ),
      );
      expect(spatial.pointerActive, isFalse);
      expect(spatial.moveX, closeTo(-0.9, 1e-4));
      expect(spatial.moveY, closeTo(0.7, 1e-4));
      expect(spatial.edgeTurnEnabled, isTrue);

      adapter.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.key(keyCode: 96, pressed: true),
      ); // A
      adapter.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.key(keyCode: 102, pressed: true),
      ); // L1
      adapter.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.key(keyCode: 103, pressed: true),
      ); // R1

      final remote = adapter.mapper.toRemoteControllerState();
      expect(remote.mode, RemoteControllerMode.joystick);
      expect(remote.stickX, closeTo(-0.9, 1e-4));
      expect(remote.stickY, closeTo(0.7, 1e-4));
      expect(remote.dpadX, -1.0);
      expect(remote.dpadY, 1.0);
      expect(remote.btnA, isTrue);
      expect(remote.btnL, isTrue);
      expect(remote.btnR, isTrue);
      expect(remote.controllerVisible, isFalse);
    });

    test('rotateStick90Ccw rotates both stick axes and 4 diamond buttons 90° CCW', () {
      final arbiter = VrInputArbiter();
      addTearDown(arbiter.dispose);
      final driver = VrGamepadDriver();
      arbiter.attachDriver(driver);

      final pressedButtons = <VrGamepadButton>[];
      arbiter.addListener((e) {
        final b = e.data?[VrGamepadDriver.buttonKey] as VrGamepadButton?;
        if (b != null && e.active) pressedButtons.add(b);
      });

      final adapter = HardwareGamepadAdapter(
        driver: driver,
        configOverride: const VrMiniControllerConfig(
          mode: VrMiniControllerMode.retroGamepad,
          rotateStick90Ccw: true,
        ),
      );

      // Pushing UP on left hand when vertical @+C remote is rotated 90° CCW
      // corresponds to raw physical +X -> must map to +Y (UP).
      adapter.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.motion(axisX: 1.0, axisY: 0.0),
      );
      expect(adapter.mapper.stickX, closeTo(0.0, 1e-4));
      expect(adapter.mapper.stickY, closeTo(1.0, 1e-4));

      // Pushing RIGHT on left hand corresponds to raw physical -Y -> must map to +X (RIGHT).
      adapter.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.motion(axisX: 0.0, axisY: -1.0),
      );
      expect(adapter.mapper.stickX, closeTo(1.0, 1e-4));
      expect(adapter.mapper.stickY, closeTo(0.0, 1e-4));

      // Diamond rotated 90° CCW:
      // Plastic B (97, now South) -> A
      // Plastic D (100, now East) -> B
      // Plastic C (99, now West)  -> X
      // Plastic A (96, now North) -> Y
      for (final code in [97, 100, 99, 96]) {
        adapter.debugHandleNativeEvent(
          VrRawHardwareControllerEvent.key(keyCode: code, pressed: true),
        );
      }
      expect(pressedButtons, [
        VrGamepadButton.a,
        VrGamepadButton.b,
        VrGamepadButton.x,
        VrGamepadButton.y,
      ]);
    });
  });

  group('VrMiniControllerConfig & VrMiniControllerSettings', () {
    test('persists and restores config cleanly', () async {
      const custom = VrMiniControllerConfig(
        mode: VrMiniControllerMode.pointer,
        rotateStick90Ccw: true,
        invertY: true,
        swapTriggers: true,
      );
      await VrMiniControllerSettings.instance.updateConfig(custom);
      expect(VrMiniControllerSettings.instance.value, custom);

      // Reset in-memory cache and restore from SharedPreferences.
      VrMiniControllerSettings.instance.resetForTesting();
      expect(
        VrMiniControllerSettings.instance.value.mode,
        VrMiniControllerMode.retroGamepad,
      );
      await VrMiniControllerSettings.instance.restore();
      expect(VrMiniControllerSettings.instance.value, custom);
    });
  });

  group('Universal controller auto-detection (PS4/PS5/Xbox/Air Mouse/Mini VR)', () {
    test('classifies DualSense+Gyro, Xbox, Shinecon B03, and Air Mouse accurately', () {
      expect(
        VrDetectedHardwareController.classify(
          name: 'DualSense Wireless Controller',
          vendorId: 0x054C,
          hasLeftStick: true,
          hasRightStick: true,
          hasGyroscope: true,
        ),
        VrHardwareControllerKind.dualStickGyro,
      );
      expect(
        VrDetectedHardwareController.classify(
          name: 'Xbox Wireless Controller',
          vendorId: 0x045E,
          hasLeftStick: true,
          hasRightStick: true,
          hasGyroscope: false,
        ),
        VrHardwareControllerKind.dualStickStandard,
      );
      expect(
        VrDetectedHardwareController.classify(
          name: 'VR SHINECON SC-B03',
          hasLeftStick: true,
          hasRightStick: false,
        ),
        VrHardwareControllerKind.miniSingleStick,
      );
      expect(
        VrDetectedHardwareController.classify(
          name: 'VR-PARK',
          isAirMouse: true,
          hasLeftStick: false,
          hasRightStick: false,
        ),
        VrHardwareControllerKind.miniSingleStick,
      );
      expect(
        VrDetectedHardwareController.classify(
          name: 'G10S Pro Air Mouse',
          isAirMouse: true,
        ),
        VrHardwareControllerKind.airMouseGyro,
      );
    });

    test('Dual-Stick + 6-axis Gyro drives walk, right-stick look, proportional L2/R2, and 3DoF laser simultaneously', () {
      final arbiter = VrInputArbiter();
      addTearDown(arbiter.dispose);
      final driver = VrGamepadDriver();
      arbiter.attachDriver(driver);

      final spatial = VrSpatialInputState();
      arbiter.addListener(spatial.handleEvent);

      final adapter = HardwareGamepadAdapter(driver: driver);

      // 1. Native Android device discovery reports PS5/Model 4827 with gyro.
      adapter.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.device(
          device: VrDetectedHardwareController(
            deviceId: 7,
            name: 'Wireless Controller 4827',
            vendorId: 0x054C,
            kind: VrHardwareControllerKind.dualStickGyro,
            hasLeftStick: true,
            hasRightStick: true,
            hasDpadHat: true,
            hasAnalogTriggers: true,
            hasGyroscope: true,
            hasTouchpad: true,
          ),
        ),
      );
      expect(
        adapter.mapper.effectiveKind,
        VrHardwareControllerKind.dualStickGyro,
      );

      // 2. Move left stick (walk), right stick (look), and proportional triggers.
      adapter.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.motion(
          deviceId: 7,
          deviceName: 'Wireless Controller 4827',
          axisX: 0.6,
          axisY: 0.8,
          rightX: -0.75,
          rightY: 0.4,
          hatX: 1.0,
          lTrigger: 0.35,
          rTrigger: 0.85,
          hasRightStick: true,
        ),
      );
      expect(spatial.moveX, closeTo(0.6, 1e-4));
      expect(spatial.moveY, closeTo(0.8, 1e-4));
      expect(spatial.edgeTurnEnabled, isFalse);
      expect(spatial.lookX, closeTo(-0.75, 1e-4));
      expect(spatial.lookY, closeTo(0.4, 1e-4));

      // 3. External 6-axis gyroscope rotates wrist -> steers 3DoF laser pointer!
      adapter.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.gyro(
          deviceId: 7,
          deviceName: 'Wireless Controller 4827',
          gyroX: 1.2, // pitch up
          gyroY: -2.0, // yaw right (-gy -> +laserX)
          gyroZ: 0.0,
          dtSeconds: 0.05,
        ),
      );
      expect(spatial.pointerActive, isTrue);
      expect(adapter.mapper.isGyroPointerActive, isTrue);
      expect(adapter.mapper.laserX, greaterThan(0.05));
      expect(adapter.mapper.laserY, greaterThan(0.03));

      final remote = adapter.mapper.toRemoteControllerState();
      expect(remote.stickX, closeTo(0.6, 1e-4));
      expect(remote.turnRate, closeTo(-0.75, 1e-4));
      expect(remote.pitchRate, closeTo(0.4, 1e-4));
      expect(remote.dpadX, 1.0);
      expect(remote.throttle, closeTo(0.85, 1e-4));
      expect(remote.brake, closeTo(0.35, 1e-4));
      expect(remote.laserSlideActive, isTrue);

      // 4. Pressing L3 (106) recenters view and resets gyro laser pointer.
      adapter.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.key(keyCode: 106, pressed: true),
      );
      expect(spatial.pointerActive, isFalse);
      expect(adapter.mapper.laserX, 0.0);
      expect(adapter.mapper.laserY, 0.0);
    });

    test('Bluetooth 3DoF Air Mouse drives head-relative laser pointer and clicks', () {
      final arbiter = VrInputArbiter();
      addTearDown(arbiter.dispose);
      final driver = VrGamepadDriver();
      arbiter.attachDriver(driver);

      final spatial = VrSpatialInputState();
      final buttons = <(VrInputType, VrGamepadButton?, bool)>[];
      arbiter.addListener((e) {
        spatial.handleEvent(e);
        if (e.type == VrInputType.trigger || e.type == VrInputType.back) {
          buttons.add((
            e.type,
            e.data?[VrGamepadDriver.buttonKey] as VrGamepadButton?,
            e.active,
          ));
        }
      });

      final adapter = HardwareGamepadAdapter(driver: driver);
      adapter.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.airMouse(
          deviceId: 12,
          deviceName: 'G10S Air Mouse',
          deltaX: 40.0,
          deltaY: -30.0,
          primaryDown: true,
        ),
      );

      expect(
        adapter.mapper.effectiveKind,
        VrHardwareControllerKind.airMouseGyro,
      );
      expect(spatial.pointerActive, isTrue);
      expect(adapter.mapper.laserX, greaterThan(0.1));
      expect(adapter.mapper.laserY, greaterThan(0.1));
      expect(buttons, contains((VrInputType.trigger, VrGamepadButton.r2, true)));

      adapter.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.airMouse(
          deviceId: 12,
          deviceName: 'G10S Air Mouse',
          primaryDown: false,
          secondaryDown: true,
        ),
      );
      expect(buttons, contains((VrInputType.back, VrGamepadButton.b, true)));
    });

    test('identifies verified LinYuvo KS31, KS42, and KS52 profiles and L/R hands', () {
      expect(
        VrVerifiedControllerProfile.match(name: 'LinYuvo KS31 (L)'),
        VrVerifiedControllerProfile.linyuvoKs31,
      );
      expect(
        VrVerifiedControllerProfile.match(name: 'LinYuvo KS42-R'),
        VrVerifiedControllerProfile.linyuvoKs42,
      );
      expect(
        VrVerifiedControllerProfile.match(name: 'LinYuvo KS52 Pro'),
        VrVerifiedControllerProfile.linyuvoKs52,
      );
      expect(
        VrVerifiedControllerProfile.match(name: 'LinYuvo KS53 (R)'),
        VrVerifiedControllerProfile.linyuvoKs53,
      );
      expect(
        VrControllerHand.infer(name: 'LinYuvo KS42 (L)'),
        VrControllerHand.left,
      );
      expect(
        VrControllerHand.infer(name: 'LinYuvo KS52-R'),
        VrControllerHand.right,
      );
      expect(
        VrControllerHand.infer(name: 'LinYuvo KS53-L'),
        VrControllerHand.left,
      );
      expect(
        VrControllerHand.infer(vendorId: 0x057E, productId: 0x2006),
        VrControllerHand.left,
      );
      expect(
        VrControllerHand.infer(vendorId: 0x057E, productId: 0x2007),
        VrControllerHand.right,
      );
      expect(
        VrControllerHand.infer(name: 'DualSense Wireless Controller'),
        VrControllerHand.none,
      );
    });

    test('Dual-Hand Split LinYuvo KS42/KS52 L+R merges left walk, right 360 look, and right 6-axis gyro cleanly', () {
      final arbiter = VrInputArbiter();
      addTearDown(arbiter.dispose);
      final driver = VrGamepadDriver();
      arbiter.attachDriver(driver);

      final spatial = VrSpatialInputState();
      arbiter.addListener(spatial.handleEvent);

      final adapter = HardwareGamepadAdapter(driver: driver);

      // 1. Android device scan publishes merged Left + Right LinYuvo KS52 pair.
      final deviceEvent = VrRawHardwareControllerEvent.tryParse({
        'type': 'device',
        'connected': true,
        'deviceId': 22,
        'deviceName': 'LinYuvo KS52 (R)',
        'verifiedProfileId': 'linyuvo_ks52',
        'isSplitPair': true,
        'leftHandConnected': true,
        'rightHandConnected': true,
        'leftDeviceName': 'LinYuvo KS52 (L)',
        'rightDeviceName': 'LinYuvo KS52 (R)',
        'hasLeftStick': true,
        'hasRightStick': true,
        'hasAnalogTriggers': true,
        'hasGyroscope': true,
      })!;
      adapter.debugHandleNativeEvent(deviceEvent);

      expect(
        adapter.mapper.effectiveKind,
        VrHardwareControllerKind.dualHandSplitGyro,
      );
      expect(
        adapter.mapper.detectedController.verifiedProfile,
        VrVerifiedControllerProfile.linyuvoKs52,
      );
      expect(adapter.mapper.detectedController.isSplitPair, isTrue);
      expect(
        adapter.mapper.detectedController.capabilityBadges,
        containsAll(<String>[
          'Verificado VRlizate',
          '2 Manos (Izq + Der)',
          'Hall Effect',
          'Botones Mecánicos',
          'Giroscopio 6-Ejes',
          'USB-C',
        ]),
      );

      // 2. Left hand walks + holds left brake trigger.
      adapter.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.motion(
          deviceId: 21,
          deviceName: 'LinYuvo KS52 (L)',
          hand: VrControllerHand.left,
          axisX: 0.45,
          axisY: 0.9,
          lTrigger: 0.4,
        ),
      );
      expect(spatial.moveX, closeTo(0.45, 1e-4));
      expect(spatial.moveY, closeTo(0.9, 1e-4));
      expect(spatial.edgeTurnEnabled, isFalse);

      // 3. Right hand sends look stick on axisX/Y + right throttle -> MUST NOT erase left walk!
      adapter.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.motion(
          deviceId: 22,
          deviceName: 'LinYuvo KS52 (R)',
          hand: VrControllerHand.right,
          axisX: -0.7,
          axisY: 0.3,
          rTrigger: 0.85,
        ),
      );
      expect(spatial.moveX, closeTo(0.45, 1e-4));
      expect(spatial.moveY, closeTo(0.9, 1e-4));
      expect(spatial.lookX, closeTo(-0.7, 1e-4));
      expect(spatial.lookY, closeTo(0.3, 1e-4));

      // 4. Right hand 6-axis gyro updates Dual-IMU immediately, and holding R
      //    activates the 3DoF laser pointer cleanly (official KS31/Dual-Hand standard).
      adapter.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.key(
          deviceId: 22,
          deviceName: 'LinYuvo KS52 (R)',
          hand: VrControllerHand.right,
          keyCode: 103, // R bumper -> hold to activate 3DoF laser
          pressed: true,
        ),
      );
      adapter.debugHandleNativeEvent(
        const VrRawHardwareControllerEvent.gyro(
          deviceId: 22,
          deviceName: 'LinYuvo KS52 (R)',
          hand: VrControllerHand.right,
          gyroX: 1.0,
          gyroY: -1.8,
          gyroZ: 0.0,
          dtSeconds: 0.05,
        ),
      );
      expect(spatial.pointerActive, isTrue);
      expect(adapter.mapper.isGyroPointerActive, isTrue);

      final remote = adapter.mapper.toRemoteControllerState();
      expect(remote.stickX, closeTo(0.45, 1e-4));
      expect(remote.stickY, closeTo(0.9, 1e-4));
      expect(remote.turnRate, closeTo(-0.7, 1e-4));
      expect(remote.pitchRate, closeTo(0.3, 1e-4));
      expect(remote.brake, closeTo(0.4, 1e-4));
      expect(remote.throttle, closeTo(0.85, 1e-4));
      expect(remote.laserSlideActive, isTrue);
    });
  });
}
