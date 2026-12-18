import 'package:flutter_test/flutter_test.dart';
import 'package:vrlizate_joystick/vrlizate_joystick.dart';

VrRawHardwareControllerEvent key(
  int code,
  bool down, {
  String name = 'VR-PARK',
  int id = 12,
}) => VrRawHardwareControllerEvent.key(
  deviceName: name,
  deviceId: id,
  keyCode: code,
  pressed: down,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => VrMiniControllerSettings.instance.resetForTesting());

  testWidgets('brief media pulses move until idle and merge across frames', (
    tester,
  ) async {
    final mapper = VrMiniControllerMapper();
    final channel = VrHardwareControllerChannel.instance;
    final edges = <bool>[];
    final sub = channel.events.listen((e) {
      edges.add(e.pressed);
      mapper.handleNativeEvent(e);
    });
    addTearDown(sub.cancel);
    for (var i = 0; i < 2; i++) {
      channel.debugEmitEvent(key(24, true));
      await tester.pump(const Duration(milliseconds: 1));
      channel.debugEmitEvent(key(24, false));
      await tester.pump(const Duration(milliseconds: 80));
      expect(mapper.stickY, 1);
    }
    expect(edges, [true]);
    await tester.pump(const Duration(milliseconds: 40));
    expect(mapper.stickY, 0);
    expect(edges, [true, false]);
    channel.debugEmitEvent(key(25, true));
    channel.debugEmitEvent(key(25, false));
    expect(mapper.stickY, -1);
    channel.debugEmitEvent(
      const VrRawHardwareControllerEvent.reset(deviceName: 'VR-PARK'),
    );
    expect(mapper.stickY, 0);
    final count = edges.length;
    await tester.pump(const Duration(milliseconds: 150));
    expect(edges, hasLength(count));
  });

  test(
    'volume is never mapped for phone buttons, virtual or unrelated devices',
    () {
      final mapper = VrMiniControllerMapper();
      for (final other in [
        key(24, true, name: 'gpio-keys'),
        key(25, true, id: -1),
        key(24, true, name: 'VR-PARK keyboard'),
      ]) {
        expect(mapper.handleNativeEvent(other), isFalse);
        expect(mapper.stickY, 0);
      }
      mapper.handleNativeEvent(key(88, true));
      expect(mapper.stickX, -1);
      mapper.handleNativeEvent(key(88, false));
      expect(mapper.stickX, 0);
      mapper.handleNativeEvent(key(87, true));
      expect(mapper.stickX, 1);
    },
  );

  test('optional remote volume keys can confirm and go back', () {
    final old = VrMiniControllerConfig.fromJson({});
    expect(old.vrParkVolumeButtons, isFalse);
    final config = old.copyWith(vrParkVolumeButtons: true);
    expect(VrMiniControllerConfig.fromJson(config.toJson()), config);
    final mapper = VrMiniControllerMapper(configOverride: config);
    for (final code in [24, 25]) {
      mapper.handleNativeEvent(key(code, true));
      final frame = mapper.toRemoteControllerState();
      expect(frame.btnA, code == 24);
      expect(frame.btnB, code == 25);
      expect(frame.stickY, 0);
      mapper.handleNativeEvent(key(code, false));
      final idle = mapper.toRemoteControllerState();
      expect(idle.btnA || idle.btnB, isFalse);
    }
  });

  test('15-count mouse sample walks at full scale but only nudges laser', () {
    const motion = VrRawHardwareControllerEvent.motion(
      relative: true,
      deviceId: 12,
      deviceName: 'VR-PARK',
      axisX: 15 / 16,
    );
    const idle = VrRawHardwareControllerEvent.motion(
      relative: true,
      deviceId: 12,
      deviceName: 'VR-PARK',
    );
    final walk = VrMiniControllerMapper();
    walk.handleNativeEvent(motion);
    expect(walk.stickX, 15 / 16);
    walk.handleNativeEvent(idle);
    expect(walk.stickX, 0);
    const cfg = VrMiniControllerConfig(mode: VrMiniControllerMode.pointer);
    final laser = VrMiniControllerMapper(configOverride: cfg);
    laser.handleNativeEvent(motion);
    laser.handleNativeEvent(idle);
    expect(laser.laserX, closeTo(15 / 16 * .10 * cfg.pointerRangeX, 1e-6));
    expect(laser.stickX, 0);
  });

  testWidgets('dedicated remote menus ignore repeats, reset and phone keys', (
    tester,
  ) async {
    final channel = VrHardwareControllerChannel.instance;
    final menus = <VrHardwareMenuAction>[];
    final keys = <int?>[];
    final sub = channel.menuActions.listen(menus.add);
    final raw = channel.events.listen((e) => keys.add(e.keyCode));
    addTearDown(sub.cancel);
    addTearDown(raw.cancel);

    for (final code in [108, 109, 85, 110, 82]) {
      channel.debugEmitEvent(key(code, true));
      channel.debugEmitEvent(key(code, true));
      channel.debugEmitEvent(key(code, false));
    }
    expect(menus, [
      VrHardwareMenuAction.apps,
      VrHardwareMenuAction.settings,
      VrHardwareMenuAction.apps,
      VrHardwareMenuAction.settings,
      VrHardwareMenuAction.apps,
    ]);
    expect(keys, isEmpty);
    channel.debugEmitEvent(key(108, true, id: 0));
    channel.debugEmitEvent(key(109, true, name: 'PS4'));
    channel.debugEmitEvent(key(26, true, name: 'gpio-keys'));
    expect(keys, [108, 109, 26]);
    expect(menus, hasLength(5));
    channel.debugEmitEvent(key(109, true));
    channel.debugEmitEvent(const VrRawHardwareControllerEvent.reset());
    channel.debugEmitEvent(key(109, true));
    channel.debugEmitEvent(key(109, false));
    expect(menus, hasLength(7));
  });

  testWidgets(
    'four-input mouse gives immediate A/B and six independent shortcuts',
    (tester) async {
      final c = VrHardwareControllerChannel.instance;
      final menus = <VrHardwareMenuAction>[];
      final keys = <(int?, bool)>[];
      final sub = c.menuActions.listen(menus.add);
      final raw = c.events.listen((e) {
        if (e.kind == VrRawHardwareEventKind.key) {
          keys.add((e.keyCode, e.pressed));
        }
      });
      addTearDown(sub.cancel);
      addTearDown(raw.cancel);
      void tap(int code) {
        for (final action in ['down', 'down', 'up']) {
          c.debugEmitEvent(
            VrRawHardwareControllerEvent.tryParse({
              'type': 'key',
              'hasMouseSource': true,
              'deviceId': 27,
              'deviceName': 'VR-PARK',
              'keyCode': code,
              'action': action,
            })!,
          );
        }
      }

      for (final code in [96, 97]) {
        c.debugEmitEvent(key(code, true));
        c.debugEmitEvent(key(code, false));
      }
      expect(keys, [(96, true), (96, false), (97, true), (97, false)]);
      keys.clear();
      for (final sequence in [
        [24],
        [25],
        [24, 24],
        [25, 25],
        [24, 25],
        [25, 24],
      ]) {
        for (final code in sequence) {
          tap(code);
          await tester.pump(const Duration(milliseconds: 154));
        }
        await tester.pump(const Duration(milliseconds: 360));
      }
      expect(keys, [
        for (final code in [99, 100, 103, 102]) ...[
          (code, true),
          (code, false),
        ],
      ]);
      expect(menus, [VrHardwareMenuAction.apps, VrHardwareMenuAction.settings]);
      keys.clear();
      tap(25);
      c.debugEmitEvent(const VrRawHardwareControllerEvent.reset());
      await tester.pump(const Duration(seconds: 1));
      expect(keys, isEmpty);
      final original = VrMiniControllerConfig.fromJson({});
      expect(original.vrParkShortcuts, isTrue);
      final disabled = original.copyWith(vrParkShortcuts: false);
      expect(VrMiniControllerConfig.fromJson(disabled.toJson()), disabled);
      VrMiniControllerSettings.instance.resetForTesting(disabled);
      tap(24);
      await tester.pump(const Duration(milliseconds: 400));
      expect(keys, [(24, true), (24, false)]);
    },
  );

  test(
    'VR-PARK keeps A/B and shoulders in both layouts with rotated stick',
    () {
      for (final mode in VrMiniControllerMode.values) {
        final pad = VrMiniControllerMapper(
          configOverride: VrMiniControllerConfig(
            mode: mode,
            rotateStick90Ccw: true,
          ),
        );
        for (final code in [96, 97, 99, 100, 102, 103]) {
          pad.handleNativeEvent(key(code, true));
          final f = pad.toRemoteControllerState();
          expect(
            [f.btnA, f.btnB, f.btnX, f.btnY, f.btnL, f.btnR],
            [
              for (final id in [96, 97, 99, 100, 102, 103]) id == code,
            ],
            reason: '$mode key $code',
          );
          pad.handleNativeEvent(key(code, false));
          final idle = pad.toRemoteControllerState();
          expect(
            idle.btnA ||
                idle.btnB ||
                idle.btnX ||
                idle.btnY ||
                idle.btnR ||
                idle.btnL,
            isFalse,
          );
        }
      }
    },
  );
}
