import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:vrlizate/vrlizate.dart' show VrPinchFinger;
import 'package:vrlizate_joystick/vrlizate_joystick.dart';

List<Map<String, double>> _nativeLandmarks({
  required double cx,
  required double cy,
  required double palmSpan,
  int? pinchTipIdx,
}) {
  final pts = List<Map<String, double>>.generate(
    21,
    (i) => {'x': cx + (i % 4) * 0.01, 'y': cy, 'z': 0.0},
  );
  pts[0] = {'x': cx, 'y': cy + palmSpan * 0.5, 'z': 0.0};
  pts[9] = {'x': cx, 'y': cy - palmSpan * 0.5, 'z': 0.0};
  pts[4] = {'x': cx - palmSpan * 0.12, 'y': cy - palmSpan * 0.3, 'z': 0.0};
  pts[8] = {'x': cx + palmSpan * 0.5, 'y': cy - palmSpan * 0.85, 'z': 0.0};
  pts[12] = {'x': cx + palmSpan * 0.6, 'y': cy - palmSpan * 0.90, 'z': 0.0};
  pts[16] = {'x': cx + palmSpan * 0.7, 'y': cy - palmSpan * 0.80, 'z': 0.0};
  pts[20] = {'x': cx + palmSpan * 0.8, 'y': cy - palmSpan * 0.70, 'z': 0.0};
  if (pinchTipIdx != null) {
    pts[pinchTipIdx] = {
      'x': pts[4]['x']! + 0.004,
      'y': pts[4]['y']! + 0.002,
      'z': 0.0,
    };
  }
  return pts;
}

class _CameraLink implements VrControllerLink {
  final incoming = StreamController<Object?>.broadcast();

  @override
  Stream<Object?> get messages => incoming.stream;

  @override
  bool get isOpen => !incoming.isClosed;

  VrControllerModeRequest? mode;

  @override
  void add(Object data) {
    mode = VrControllerModeRequest.tryParse(data) ?? mode;
  }

  Future<void> send(Map<String, Object?> packet) async {
    incoming.add(jsonEncode(packet));
    await Future<void>.delayed(Duration.zero);
  }

  @override
  Future<void> close([int? code, String? reason]) => incoming.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Joystick camera vision parses native 21-pt left+right hands, palm depth, and 4-finger pinch into compact wire telemetry',
    () async {
      var nowUs = 1000000;
      final vision = VrJoystickCameraVisionService(
        monotonicMicroseconds: () => nowUs,
      );
      addTearDown(vision.dispose);

      await vision.setHandDetectionEnabled(true);
      expect(vision.handDetectionEnabled, isTrue);

      vision.ingestHandResultForTesting({
        'status': 'ok',
        'handsStatus': 'ok',
        'inferenceMs': 11.4,
        'hands': [
          {
            'handedness': 'left',
            'score': 0.91,
            'landmarks': _nativeLandmarks(
              cx: 0.30,
              cy: 0.52,
              palmSpan: 0.16,
              pinchTipIdx: 12, // middle pinch
            ),
          },
          {
            'handedness': 'right',
            'score': 0.94,
            'landmarks': _nativeLandmarks(
              cx: 0.72,
              cy: 0.48,
              palmSpan: 0.22,
              pinchTipIdx: 8, // index pinch
            ),
          },
        ],
      }, capturedAtUs: nowUs);

      expect(vision.hasFreshMlHandSample, isTrue);
      expect(vision.mlLeftHandConfidence, greaterThan(0.85));
      expect(vision.mlRightHandConfidence, greaterThan(0.85));
      expect(vision.mlLeftHandPinchFinger, VrPinchFinger.middleFinger);
      expect(vision.mlRightHandPinchFinger, VrPinchFinger.indexFinger);
      expect(vision.mlLeftHandPinchStrength, greaterThan(0.8));
      expect(vision.mlRightHandPinchStrength, greaterThan(0.8));
      // Right palm is larger in frame -> closer metric depth than left palm.
      expect(
        vision.mlRightHandDepthMeters!,
        lessThan(vision.mlLeftHandDepthMeters!),
      );

      final payload = vision.buildVisionTelemetryPayload(
        includeMiniFrame: false,
      );
      expect(payload, isNotNull);
      expect(payload!['opticalSource'], 'mediapipe_hand_21');
      expect(payload[VrJoystickConstants.fieldHandSource], 'mediapipe_21');
      expect(
        payload[VrJoystickConstants.fieldRightHandPinchFinger],
        'indexFinger',
      );
      expect(
        payload[VrJoystickConstants.fieldLeftHandPinchFinger],
        'middleFinger',
      );
      expect(
        (payload[VrJoystickConstants.fieldLeftHandConfidence] as num)
            .toDouble(),
        greaterThan(0.85),
      );
    },
  );
  test(
    'front camera sends each ML capture once including absence, without pixels',
    () async {
      var now = 1000000;
      final vision = VrJoystickCameraVisionService(
        monotonicMicroseconds: () => now,
      );
      addTearDown(vision.dispose);
      await vision.enableHandsSensing();
      expect(vision.isFrontHandStream, isTrue);
      vision.noteVisorClock(9000000);
      vision.ingestSyntheticMiniFrame(Uint8List(24 * 18), role: 'front');
      expect(vision.nextFrontHandTelemetry(), isNull);
      now += 9000;
      vision.ingestHandResultForTesting({
        'status': 'ok',
        'hands': [
          {
            'handedness': 'right',
            'score': .98,
            'landmarks': _nativeLandmarks(
              cx: .7,
              cy: .5,
              palmSpan: .2,
              pinchTipIdx: 8,
            ),
          },
        ],
      }, capturedAtUs: 1000000);
      final first = vision.nextFrontHandTelemetry()!;
      expect(first['joystickCameraRole'], 'front');
      expect(first['handSrc'], 'mediapipe_21');
      expect(first['rM'], isNotNull);
      expect(first['haUs'], 9000);
      expect(first['hcUs'], 9000000);
      expect(first.containsKey('joystickMiniFrame'), isFalse);
      expect(
        vision.buildVisionTelemetryPayload()!.containsKey('joystickMiniFrame'),
        isFalse,
      );
      now += 33000;
      final stamp = first['handFrameUs'] as int;
      expect(vision.nextFrontHandTelemetry(previousCaptureUs: stamp), isNull);
      vision.ingestHandResultForTesting({'status': 'ok', 'hands': []});
      final clear = vision.nextFrontHandTelemetry(previousCaptureUs: stamp)!;
      expect(clear['handFrameUs'], now);
      expect(clear['handSrc'], 'mediapipe_21');
      expect(clear['rM'], isNull);
      expect(clear['lM'], isNull);
      await vision.setDesktopOffloadPaused(true);
      expect(vision.liveHandsStatusSummary, contains('Dock'));
      expect(vision.nextFrontHandTelemetry(), isNull);
      expect(vision.hasFreshMlHandSample, isFalse);
      await vision.setDesktopOffloadPaused(false);
      expect(vision.isFrontHandStream, isTrue);
      expect(vision.nextFrontHandTelemetry(), isNull);
      now += 66000;
      vision.ingestHandResultForTesting({'status': 'ok', 'hands': []});
      expect(vision.nextFrontHandTelemetry(), isNotNull);
      for (final status in [
        'timeout',
        'thermal_backoff',
        'hands_unavailable',
      ]) {
        now += 66000;
        vision.ingestHandResultForTesting({
          'status': 'partial',
          'handsStatus': status,
          'hands': [],
        });
        expect(vision.nextFrontHandTelemetry(), isNull);
        expect(vision.hasFreshMlHandSample, isFalse);
      }
      now += 66000;
      vision.ingestHandResultForTesting({
        'status': 'partial',
        'handsStatus': 'ok',
        'hands': [],
      });
      expect(vision.nextFrontHandTelemetry(), isNotNull);
      await vision.disableHandsSensing();
      expect(vision.handDetectionEnabled, isFalse);
      expect(vision.buildVisionTelemetryPayload(), isNull);
    },
  );

  test(
    'hand clock bounds inference, link and listener delay across independent epochs',
    () async {
      var host = 3000000;
      var phone = 80000000;
      final receiver = VrRemoteControllerService(
        sessionToken: 'hands',
        nowMicroseconds: () => host,
      );
      final vision = VrJoystickCameraVisionService(
        monotonicMicroseconds: () => phone,
      );
      addTearDown(receiver.dispose);
      addTearDown(vision.dispose);
      final link = _CameraLink();
      expect(
        receiver.attachControllerLink(link, sessionToken: 'hands'),
        isTrue,
      );
      expect(link.mode!.hostClockUs, host);
      void advance(int elapsed) {
        host += elapsed;
        phone += elapsed;
      }

      advance(4000);
      vision.noteVisorClock(link.mode!.hostClockUs);
      await vision.setHandDetectionEnabled(true);

      Map<String, Object?> capture(int processingUs) {
        final captured = phone;
        advance(processingUs);
        vision.ingestHandResultForTesting({
          'status': 'ok',
          'handsStatus': 'ok',
          'hands': [
            {
              'handedness': 'right',
              'score': .97,
              'landmarks': _nativeLandmarks(
                cx: .7,
                cy: .52,
                palmSpan: .18,
                pinchTipIdx: 8,
              ),
            },
          ],
        }, capturedAtUs: captured);
        return vision.buildVisionTelemetryPayload(includeMiniFrame: false)!;
      }

      final first = capture(80000);
      expect(first[VrJoystickConstants.fieldHandAgeUs], 80000);
      advance(16000);
      await link.send(first);
      final old = receiver.latestState;
      expect(old.handFrameAgeUs, 100000);
      expect(receiver.hasTimedHandFrame, isTrue);
      expect(old.rightHandPinchStrength, greaterThan(.8));
      final delayed = capture(40000);
      advance(310000);
      await link.send(delayed);
      final next = receiver.latestState;
      expect(next.handFrameAgeUs, 354000);
      expect(old.handFrameAgeUs, 450000);
      advance(12000);
      await link.send(delayed);
      expect(receiver.latestState.handFrameRevision, next.handFrameRevision);
      expect(receiver.latestState.handFrameAgeUs, 366000);

      // A malformed future reference must not poison the next valid stamp.
      final fresh = capture(10000);
      await link.send({
        ...fresh,
        VrJoystickConstants.fieldHandCaptureFloorUs: host + 1,
      });
      expect(receiver.latestState.handFrameRevision, next.handFrameRevision);
      await link.send(fresh);
      expect(receiver.latestState.handFrameAgeUs, 14000);
      vision.noteVisorClock(null);
      final unanchored = capture(5000);
      expect(
        unanchored.containsKey(VrJoystickConstants.fieldHandCaptureFloorUs),
        isFalse,
      );
      await link.send(unanchored);
      expect(receiver.latestState.handFrameAgeUs, greaterThanOrEqualTo(250000));
      expect(receiver.hasTimedHandFrame, isFalse);
    },
  );

  test('timed empty captures expire and never cross links', () async {
    var now = 3000000;
    final receiver = VrRemoteControllerService(
      sessionToken: 'hands',
      nowMicroseconds: () => now,
    );
    addTearDown(receiver.dispose);
    final link = _CameraLink();
    expect(receiver.attachControllerLink(link, sessionToken: 'hands'), isTrue);
    expect(receiver.hasTimedHandFrame, isFalse);
    Map<String, Object?> result() => {
      'type': VrJoystickConstants.visionTelemetryMessageType,
      'handSrc': 'mediapipe_21',
      'joystickCameraRole': 'front',
      'handFrameUs': now,
      'haUs': 5000,
      'hcUs': now - 9000,
      'handConfidence': 0,
      'lhC': 0,
    };
    await link.send({...result(), 'hcUs': now + 1});
    expect(receiver.hasTimedHandFrame, isFalse);
    await link.send(result());
    expect(receiver.hasTimedHandFrame, isTrue);
    expect(receiver.latestState.handFrameAgeUs, 9000);
    now += 742000;
    expect(receiver.hasTimedHandFrame, isFalse);
    await link.send(result());
    expect(receiver.hasTimedHandFrame, isTrue);
    now += 10000;
    await link.send(
      result()
        ..remove('hcUs')
        ..remove('haUs'),
    );
    expect(receiver.hasTimedHandFrame, isFalse);
    now += 10000;
    await link.send(result());
    expect(receiver.hasTimedHandFrame, isTrue);
    final replacement = _CameraLink();
    expect(
      receiver.attachControllerLink(replacement, sessionToken: 'hands'),
      isTrue,
    );
    expect(receiver.hasTimedHandFrame, isFalse);
    await replacement.send(result());
    expect(receiver.hasTimedHandFrame, isTrue);
    await replacement.close();
    expect(receiver.hasTimedHandFrame, isFalse);
  });

  test('a slow handshake refreshes without changing controller mode', () async {
    var host = 5000000;
    var phone = 100000;
    final receiver = VrRemoteControllerService(
      sessionToken: 'hands',
      nowMicroseconds: () => host,
    );
    final vision = VrJoystickCameraVisionService(
      monotonicMicroseconds: () => phone,
    );
    final session = VrControllerModeSession();
    addTearDown(receiver.dispose);
    addTearDown(vision.dispose);
    final link = _CameraLink();
    expect(receiver.attachControllerLink(link, sessionToken: 'hands'), isTrue);
    void advance(int us) {
      host += us;
      phone += us;
    }

    advance(350000);
    expect(
      session.accept(link.mode!.toJson(), onClock: vision.noteVisorClock),
      isNotNull,
    );
    final original = session.revision;
    Future<void> send() async {
      vision.ingestSyntheticMiniFrame(Uint8List(24 * 18), role: 'front');
      final frame = vision.buildVisionTelemetryPayload(
        includeMiniFrame: false,
      )!;
      advance(10000);
      await link.send(frame);
    }

    advance(2000000);
    await send();
    expect(receiver.latestState.handFrameAgeUs, 360000);
    expect(link.mode!.hostClockUs, host);
    advance(5000);
    expect(
      session.accept(link.mode!.toJson(), onClock: vision.noteVisorClock),
      isNull,
    );
    expect(session.revision, original);
    advance(90000);
    await send();
    expect(receiver.latestState.handFrameAgeUs, 15000);
  });

  test(
    'legacy framed peers bound excess delay and keep the original age on ML refinement',
    () async {
      var now = 3000000;
      final receiver = VrRemoteControllerService(
        sessionToken: 'hands',
        nowMicroseconds: () => now,
      );
      addTearDown(receiver.dispose);
      final link = _CameraLink();
      expect(
        receiver.attachControllerLink(link, sessionToken: 'hands'),
        isTrue,
      );
      const coarse = {
        'type': VrJoystickConstants.visionTelemetryMessageType,
        'handFrameUs': 1000000,
        'handConfidence': .3,
        'handSrc': 'heuristic_edges_chroma',
      };
      await link.send(coarse);
      now += 270000;
      await link.send({...coarse, 'handSrc': 'mediapipe_21'});
      expect(receiver.latestState.handFrameAgeUs, 270000);
      now += 40000;
      await link.send({...coarse, 'handFrameUs': 1040000});
      expect(receiver.latestState.handFrameAgeUs, 270000);
      final newLink = _CameraLink();
      expect(
        receiver.attachControllerLink(newLink, sessionToken: 'hands'),
        isTrue,
      );
      await newLink.send({...coarse, 'handFrameUs': 42});
      expect(receiver.latestState.handFrameAgeUs, 0);
    },
  );

  test(
    'capture revisions survive stick input and clear missing hands',
    () async {
      var now = 1000000;
      final vision = VrJoystickCameraVisionService(
        monotonicMicroseconds: () => now,
      );
      final receiver = VrRemoteControllerService(
        sessionToken: 'hands',
        nowMicroseconds: () => now,
      );
      final link = _CameraLink();
      addTearDown(vision.dispose);
      addTearDown(receiver.dispose);
      expect(
        receiver.attachControllerLink(link, sessionToken: 'hands'),
        isTrue,
      );
      await vision.setHandDetectionEnabled(true);
      Map<String, Object?> capture(List<String> sides) {
        vision.ingestHandResultForTesting({
          'status': 'ok',
          'handsStatus': 'ok',
          'hands': [
            for (final side in sides)
              {
                'handedness': side,
                'score': .95,
                'landmarks': _nativeLandmarks(
                  cx: side == 'left' ? .3 : .7,
                  cy: .52,
                  palmSpan: .16,
                  pinchTipIdx: 8,
                ),
              },
          ],
        }, capturedAtUs: now);
        return vision.buildVisionTelemetryPayload(includeMiniFrame: false)!;
      }

      final both = capture(['left', 'right']);
      expect(both[VrJoystickConstants.fieldHandFrameUs], now);
      await link.send(both);
      final first = receiver.latestState.handFrameRevision;
      expect(first, greaterThan(0));
      expect(receiver.latestState.leftMudraWire, isNotNull);
      expect(receiver.latestState.rightMudraWire, isNotNull);
      now += 80000;
      await link.send(
        vision.buildVisionTelemetryPayload(includeMiniFrame: false)!,
      );
      await link.send({
        'sequence': 1,
        'qx': 0,
        'qy': 0,
        'qz': 0,
        'qw': 1,
        'stickX': .7,
        'stickY': 0,
      });
      expect(receiver.latestState.stickX, closeTo(.7, .001));
      expect(receiver.latestState.handFrameRevision, first);
      final leftOnly = capture(['left']);
      await link.send(leftOnly);
      expect(receiver.latestState.handFrameRevision, first + 1);
      expect(receiver.latestState.leftMudraWire, isNotNull);
      expect(receiver.latestState.rightMudraWire, isNull);
      expect(receiver.latestState.handConfidence, 0);
      now += 40000;
      final none = capture([]);
      expect(none[VrJoystickConstants.fieldHandSource], 'mediapipe_21');
      expect(none[VrJoystickConstants.fieldLeftMudraWire], isNull);
      expect(none[VrJoystickConstants.fieldRightMudraWire], isNull);
      await link.send(none);
      await link.send(leftOnly);
      expect(receiver.latestState.leftMudraWire, isNull);
      expect(receiver.latestState.rightMudraWire, isNull);
      expect(receiver.latestState.leftHandConfidence, 0);
      expect(receiver.latestState.handFrameRevision, first + 2);
      now += 90000;
      await link.send(capture(['right']));
      expect(receiver.latestState.rightMudraWire, isNotNull);
      final last = receiver.latestState.handFrameRevision;
      now += 800000;
      await link.send({
        'sequence': 2,
        'qx': 0,
        'qy': 0,
        'qz': 0,
        'qw': 1,
        'stickX': -.3,
        'stickY': 0,
      });
      expect(receiver.latestState.handFrameRevision, last + 1);
      expect(receiver.latestState.rightMudraWire, isNull);
      expect(receiver.latestState.stickX, closeTo(-.3, .001));
    },
  );

  test(
    'old vision snapshots clear absent fields and ignore repeated hand data',
    () async {
      var now = 1000000;
      final receiver = VrRemoteControllerService(
        sessionToken: 'hands',
        nowMicroseconds: () => now,
      );
      final link = _CameraLink();
      addTearDown(receiver.dispose);
      expect(
        receiver.attachControllerLink(link, sessionToken: 'hands'),
        isTrue,
      );
      final both = <String, Object?>{
        'type': VrJoystickConstants.visionTelemetryMessageType,
        'handSrc': 'mediapipe_21',
        'handConfidence': .95,
        'lhC': .93,
        'rM': 'r',
        'lM': 'l',
      };
      await link.send(both);
      final first = receiver.latestState.handFrameRevision;
      await link.send({
        'type': VrJoystickConstants.visionTelemetryMessageType,
        'rangeMeters': .52,
      });
      await link.send({...both, 'rangeMeters': .6});
      expect(receiver.latestState.handFrameRevision, first);
      expect(receiver.latestState.leftMudraWire, 'l');
      now += 80000;
      await link.send(
        {...both}
          ..remove('lM')
          ..remove('lhC'),
      );
      expect(receiver.latestState.handFrameRevision, first + 1);
      expect(receiver.latestState.leftMudraWire, isNull);
      expect(receiver.latestState.leftHandConfidence, isNull);
      expect(receiver.latestState.rightMudraWire, 'r');
      await link.send({
        'type': VrJoystickConstants.visionTelemetryMessageType,
        'handConfidence': .12,
      });
      expect(receiver.latestState.rightMudraWire, isNull);
      expect(receiver.latestState.handTrackingSource, isNull);
      expect(receiver.latestState.handConfidence, .12);
    },
  );
  test(
    'rear frames cannot refresh front hands and a new link resets the capture clock',
    () async {
      var now = 1000000;
      final vision = VrJoystickCameraVisionService(
        monotonicMicroseconds: () => now,
      );
      final receiver = VrRemoteControllerService(
        sessionToken: 'hands',
        nowMicroseconds: () => now,
      );
      final firstLink = _CameraLink();
      addTearDown(vision.dispose);
      addTearDown(receiver.dispose);
      expect(
        receiver.attachControllerLink(firstLink, sessionToken: 'hands'),
        isTrue,
      );
      final pixels = Uint8List(24 * 18);
      vision.ingestSyntheticMiniFrame(pixels, role: 'front');
      final first = vision.buildVisionTelemetryPayload(
        includeMiniFrame: false,
      )!;
      expect(first[VrJoystickConstants.fieldHandFrameUs], now);
      await firstLink.send(first);
      final revision = receiver.latestState.handFrameRevision;
      now += 100000;
      vision.ingestSyntheticMiniFrame(pixels, role: 'rear');
      final rear = vision.buildVisionTelemetryPayload(includeMiniFrame: false)!;
      expect(
        rear[VrJoystickConstants.fieldHandFrameUs],
        first[VrJoystickConstants.fieldHandFrameUs],
      );
      await firstLink.send(rear);
      expect(receiver.latestState.handFrameRevision, revision);
      final ml = {
        ...first,
        'handSrc': 'mediapipe_21',
        'rM': 'first',
        'handConfidence': .9,
      };
      await firstLink.send(ml);
      expect(receiver.latestState.rightMudraWire, 'first');
      await firstLink.send(ml);
      expect(receiver.latestState.handFrameRevision, revision + 1);
      final nextLink = _CameraLink();
      expect(
        receiver.attachControllerLink(nextLink, sessionToken: 'hands'),
        isTrue,
      );
      expect(receiver.latestState.rightMudraWire, isNull);
      await nextLink.send({
        ...ml,
        VrJoystickConstants.fieldHandFrameUs: 10,
        'rM': 'new-link',
      });
      expect(receiver.latestState.rightMudraWire, 'new-link');
    },
  );
  testWidgets('idle sticks can neutralize while optical captures stay live', (
    tester,
  ) async {
    var now = 1000000;
    final receiver = VrRemoteControllerService(
      sessionToken: 'hands',
      nowMicroseconds: () => now,
    );
    final link = _CameraLink();
    try {
      expect(
        receiver.attachControllerLink(link, sessionToken: 'hands'),
        isTrue,
      );
      link.incoming.add(
        jsonEncode({
          'sequence': 1,
          'qx': 0,
          'qy': 0,
          'qz': 0,
          'qw': 1,
          'stickX': .7,
          'stickY': 0,
        }),
      );
      await tester.pump();
      now += 480000;
      link.incoming.add(
        jsonEncode({
          'type': VrJoystickConstants.visionTelemetryMessageType,
          'handFrameUs': now,
          'handSrc': 'mediapipe_21',
          'handConfidence': .9,
          'rM': 'right',
        }),
      );
      await tester.pump();
      final revision = receiver.latestState.handFrameRevision;
      now += 100000;
      await tester.pump(const Duration(milliseconds: 100));
      expect(receiver.latestState.stickX, 0);
      expect(receiver.latestState.rightMudraWire, 'right');
      expect(receiver.latestState.handFrameRevision, revision);
      now += 750001;
      await tester.pump(const Duration(milliseconds: 100));
      expect(receiver.latestState.rightMudraWire, isNull);
      expect(receiver.latestState.handFrameRevision, revision + 1);
    } finally {
      receiver.dispose();
      await tester.pump();
    }
  });
}
