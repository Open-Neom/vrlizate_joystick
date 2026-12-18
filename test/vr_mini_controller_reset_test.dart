import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vrlizate/vrlizate.dart';
import 'package:vrlizate_joystick/vrlizate_joystick.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => VrMiniControllerSettings.instance.resetForTesting());

  const pointer = VrMiniControllerConfig(mode: VrMiniControllerMode.pointer);
  const idle = VrRawHardwareControllerEvent.motion(relative: true);
  const reset = VrRawHardwareControllerEvent.reset(deviceName: 'VR-PARK');

  test(
    'relative aim retains idle position and crosses center without snapping',
    () {
      final mapper = VrMiniControllerMapper(configOverride: pointer);
      final delta = VrRawHardwareControllerEvent.tryParse({
        'type': 'motion',
        'relative': true,
        'axisX': 0.04,
        'axisY': -0.02,
      })!;
      expect(delta.relative, isTrue);
      mapper.handleNativeEvent(delta);
      mapper.handleNativeEvent(delta);
      mapper.handleNativeEvent(idle);
      expect(mapper.isPointerActive, isTrue);
      expect(mapper.laserX, closeTo(0.08 * pointer.pointerRangeX, 1e-6));
      expect(mapper.laserY, closeTo(0.04 * pointer.pointerRangeY, 1e-6));
      mapper.handleNativeEvent(
        const VrRawHardwareControllerEvent.motion(
          relative: true,
          axisX: -0.08,
          axisY: -0.04,
        ),
      );
      expect(mapper.isPointerActive, isTrue);
      expect(mapper.laserX, closeTo(0, 1e-6));
      expect(mapper.laserY, closeTo(0, 1e-6));
      for (var i = 0; i < 2; i++) {
        mapper.handleNativeEvent(
          const VrRawHardwareControllerEvent.motion(
            relative: true,
            axisX: -0.8,
            axisY: 0.9,
          ),
        );
      }
      expect(mapper.laserX, -pointer.pointerRangeX);
      expect(mapper.laserY, pointer.pointerRangeY);
      mapper.handleNativeEvent(reset);
      mapper.handleNativeEvent(idle);
      expect(mapper.isPointerActive, isFalse);
      expect(mapper.laserX, 0);
      mapper.handleNativeEvent(delta);
      expect(mapper.laserX, closeTo(0.04 * pointer.pointerRangeX, 1e-6));
    },
  );

  test('relative samples stop walking on idle in both layouts', () {
    const move = VrRawHardwareControllerEvent.motion(
      relative: true,
      axisX: 0.7,
    );
    for (final cfg in [pointer, const VrMiniControllerConfig()]) {
      final mapper = VrMiniControllerMapper(configOverride: cfg);
      if (cfg == pointer) {
        mapper.handleNativeEvent(move);
        mapper.handleNativeEvent(
          const VrRawHardwareControllerEvent.key(keyCode: 99, pressed: true),
        );
        expect(mapper.isPointerActive, isFalse);
        expect(mapper.stickX, 0);
      }
      mapper.handleNativeEvent(move);
      mapper.handleNativeEvent(move);
      expect(mapper.stickX, 0.7);
      mapper.handleNativeEvent(idle);
      expect(mapper.stickX, 0);
      if (cfg == pointer) {
        mapper.handleNativeEvent(
          const VrRawHardwareControllerEvent.key(keyCode: 99, pressed: false),
        );
        expect(mapper.laserX, closeTo(0.7 * pointer.pointerRangeX, 1e-6));
      }
    }
  });

  test(
    'native reset releases only held controls once and drops stale repeats',
    () {
      final event = VrRawHardwareControllerEvent.tryParse({
        'type': 'reset',
        'deviceName': 'VR-PARK',
      })!;
      expect(event.kind, VrRawHardwareEventKind.reset);
      expect(event.deviceName, 'VR-PARK');
      final driver = VrGamepadDriver();
      final arbiter = VrInputArbiter()..attachDriver(driver);
      addTearDown(arbiter.dispose);
      final releases = <VrInputType>[];
      arbiter.addListener((e) {
        if (!e.active) releases.add(e.type);
      });
      final adapter = HardwareGamepadAdapter(driver: driver)
        ..attachToHardware();
      addTearDown(adapter.detachFromHardware);
      final channel = VrHardwareControllerChannel.instance;
      for (final code in [19, 97, 103]) {
        channel.debugEmitEvent(
          VrRawHardwareControllerEvent.key(keyCode: code, pressed: true),
        );
      }
      expect(adapter.mapper.stickY, 1);
      channel.debugEmitEvent(event);
      channel.debugEmitEvent(event);
      channel.debugEmitEvent(
        const VrRawHardwareControllerEvent.key(
          keyCode: 19,
          pressed: true,
          repeatCount: 1,
        ),
      );
      final frame = adapter.mapper.toRemoteControllerState();
      expect(frame.stickY, 0);
      expect(frame.btnB || frame.btnR || frame.btnZR, isFalse);
      expect(releases, [
        VrInputType.navigate,
        VrInputType.back,
        VrInputType.trigger,
      ]);
    },
  );

  testWidgets(
    'only the top scene receives keys and typing stays in the field',
    (tester) async {
      HardwareGamepadAdapter attach() {
        final driver = VrGamepadDriver();
        final arbiter = VrInputArbiter()..attachDriver(driver);
        addTearDown(arbiter.dispose);
        final adapter = HardwareGamepadAdapter(driver: driver)
          ..attachToHardware();
        addTearDown(adapter.detachFromHardware);
        return adapter;
      }

      final first = attach();
      final top = attach();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyW);
      expect(first.mapper.stickY, 0);
      expect(top.mapper.stickY, 1);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyW);
      top.detachFromHardware();
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: TextField(autofocus: true))),
      );
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.keyW);
      expect(first.mapper.stickY, 0);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.keyW);
    },
  );
}
