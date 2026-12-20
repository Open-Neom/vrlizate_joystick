import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;
import 'package:vrlizate_joystick/vrlizate_joystick.dart';

void main() {
  late DateTime now;
  late VrDualHandImuFusion fusion;

  setUp(() {
    now = DateTime.utc(2026, 12, 19);
    fusion = VrDualHandImuFusion(clock: () => now);
  });

  void sample(VrControllerHand hand, {double dt = .03}) {
    fusion.ingestSample(
      hand: hand,
      gyroX: 0,
      gyroY: 3,
      gyroZ: 0,
      dtSeconds: dt,
    );
  }

  test('Polling neither filters again nor leaks mutable position vectors', () {
    sample(VrControllerHand.right);
    final distance = fusion.interControllerDistanceMeters;
    final first = fusion.snapshot();
    final x = first.rightHand.headRelativePositionMeters.x;
    first.rightHand.headRelativePositionMeters.x = 42;
    for (var i = 0; i < 120; i++) {
      final next = fusion.snapshot();
      expect(next.interControllerDistanceMeters, distance);
      expect(next.rightHand.headRelativePositionMeters.x, x);
      expect(next.rightHand.sampleCount, 1);
    }
  });

  test(
    'Optical lock filters once per observation and expires without polling',
    () {
      sample(VrControllerHand.right);
      final t = now;
      fusion.applyOpticalObservation(
        distanceMeters: .8,
        confidence: .9,
        timestamp: t,
        leftPositionMeters: vm.Vector3(-.4, 0, 0),
      );
      final filtered = fusion.interControllerDistanceMeters;
      now = now.add(const Duration(milliseconds: 220));
      sample(VrControllerHand.right);
      fusion.applyOpticalObservation(
        distanceMeters: .2,
        confidence: 1,
        timestamp: t.subtract(const Duration(milliseconds: 1)),
      );
      expect(fusion.snapshot().interControllerDistanceMeters, filtered);
      expect(
        fusion.snapshot().leftHand.headRelativePositionMeters.x,
        closeTo(-.4, .001),
      );
      now = t.add(const Duration(milliseconds: 451));
      expect(fusion.distanceSource, VrControllerDistanceSource.biomechanical);
      final fallback = fusion.snapshot();
      expect(fallback.opticalConfidence, 0);
      expect(
        fallback.interControllerDistanceMeters,
        fusion.interControllerDistanceMeters,
      );
      expect(fallback.interControllerDistanceMeters, lessThan(.4));
      expect(
        fallback.leftHand.headRelativePositionMeters.x,
        closeTo(-.17, .001),
      );
      now = t.add(const Duration(milliseconds: 600));
      expect(
        fusion.distanceSource,
        VrControllerDistanceSource.calibratedDefault,
      );
      expect(
        fusion.interControllerDistanceMeters,
        fusion.calibratedRestingSpanMeters,
      );
    },
  );

  test('Each half ages independently of invalid input and the other hand', () {
    final first = now;
    sample(VrControllerHand.left);
    now = now.add(const Duration(milliseconds: 251));
    sample(VrControllerHand.left, dt: double.nan);
    sample(VrControllerHand.left, dt: .8);
    sample(VrControllerHand.right);
    final pair = fusion.snapshot();
    expect(pair.leftHand.lastSampleAt, first);
    expect(pair.leftHand.sampleCount, 1);
    expect(pair.leftHand.imuActive, isFalse);
    expect(pair.rightHand.imuActive, isTrue);
    expect(pair.rightHand.lastSampleAt, now);
    expect(fusion.hasDualImu, isFalse);
    fusion.reset();
    expect(fusion.snapshot().rightHand.lastSampleAt, isNull);
    expect(fusion.rightImuActive, isFalse);
  });

  test('Channel and mapper preserve the full weighted heartbeat interval', () {
    VrMiniControllerSettings.instance.resetForTesting();
    final mapper = VrMiniControllerMapper(clock: () => now);
    final event = VrRawHardwareControllerEvent.tryParse({
      'type': 'gyro',
      'hand': 'right',
      'deviceId': 20,
      'deviceName': 'Nintendo Switch Right Joy-Con IMU',
      'vendorId': 0x057E,
      'productId': 0x2007,
      'gy': 0.25,
      'dt': .11,
    })!;
    expect(event.dtSeconds, .11);
    expect(mapper.handleNativeEvent(event), isTrue);
    expect(mapper.dualHandState.rightHand.yawRad, closeTo(-.0275, 1e-8));
    expect(
      VrRawHardwareControllerEvent.tryParse({'type': 'gyro', 'dt': 1.0}),
      isNull,
    );
  });
}
