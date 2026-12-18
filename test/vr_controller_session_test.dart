import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;
import 'package:vrlizate/vrlizate.dart';
import 'package:vrlizate_joystick/vrlizate_joystick.dart';

class _Input implements VrObservableControllerLink {
  final inbound = StreamController<Object?>.broadcast();
  @override
  final ValueNotifier<VrControllerLinkQuality> linkQualityListenable =
      ValueNotifier(
        const VrControllerLinkQuality(
          transport: VrControllerFastTransport.udp5Ghz,
        ),
      );
  @override
  Stream<Object?> get messages => inbound.stream;
  @override
  bool get isOpen => !inbound.isClosed;
  @override
  void add(Object data) {}
  Future<void> emit(Object o) async {
    inbound.add(o);
    await Future<void>.delayed(Duration.zero);
  }

  @override
  Future<void> close([int? code, String? reason]) => inbound.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Mando: cambio de cámara y cambio de sesión', () async {
    final svc = VrRemoteControllerService();
    addTearDown(svc.dispose);
    final input = _Input();
    expect(
      svc.attachControllerLink(input, sessionToken: svc.sessionToken),
      true,
    );
    final mini = base64Encode(Uint8List(24 * 18)..fillRange(0, 432, 73));
    Future<void> send(String role, bool withFrame) => input.emit(
      jsonEncode({
        'type': 'vrlizate.visionTelemetry',
        'joystickCameraRole': role,
        if (withFrame) ...{
          'joystickMiniFrame': mini,
          'leftFootU': .333,
          'rangeMeters': .66,
        },
      }),
    );
    await send('rear_floor', true);
    expect(svc.latestState.joystickMiniFrame, mini);
    expect(svc.latestState.leftFootU, closeTo(.333, .001));
    expect(svc.latestState.rangeMeters, closeTo(.66, .001));
    await send('front_upper', false);
    expect(svc.latestState.joystickMiniFrame, isNull);
    expect(svc.latestState.joystickCameraRole, 'front_upper');
    await input.close();
    await Future<void>.delayed(Duration.zero);
    expect(svc.latestState.joystickCameraRole, isNull);
    expect(svc.latestState.leftFootU, isNull);
    expect(svc.latestState.rangeMeters, isNull);
    final next = _Input();
    expect(
      svc.attachControllerLink(next, sessionToken: svc.sessionToken),
      isTrue,
    );
    await next.emit(
      VrCompactGamepadFrame(
        sequence: 1,
        senderTimestampMicroseconds: 30000,
        orientation: vm.Quaternion.identity(),
        angularVelocity: vm.Vector3.zero(),
      ),
    );
    expect(svc.latestState.joystickCameraRole, isNull);
    expect(svc.latestState.leftFootU, isNull);
    expect(svc.latestState.rangeMeters, isNull);
  });
  test(
    'RTT del enlace se divide una sola vez y caduca al volver a BLE',
    () async {
      final svc = VrRemoteControllerService();
      addTearDown(svc.dispose);
      final link = _Input();
      expect(
        svc.attachControllerLink(link, sessionToken: svc.sessionToken),
        isTrue,
      );
      var seq = 0;
      Future<void> check(double? rtt, double? oneWay, double expected) async {
        link.linkQualityListenable.value = VrControllerLinkQuality(
          transport: rtt == null && oneWay == null
              ? VrControllerFastTransport.bleSinglePacket
              : VrControllerFastTransport.udp5Ghz,
          rttMs: rtt,
          oneWayEstimateMs: oneWay,
        );
        await link.emit(
          VrCompactGamepadFrame(
            sequence: ++seq,
            senderTimestampMicroseconds: 30000 * seq,
            orientation: vm.Quaternion.identity(),
            angularVelocity: vm.Vector3(0, 1, 0),
          ),
        );
        final q = svc.latestState.orientation;
        expect(2000 * math.atan2(q.y, q.w), closeTo(expected, 1));
      }

      await check(null, null, 8);
      await check(40, 20, 28);
      await check(80, 40, 48);
      await check(null, null, 8);
      await check(null, 20, 28);
      await check(double.nan, null, 8);
    },
  );
}
