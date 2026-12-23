import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;
import 'package:vrlizate/vrlizate.dart';
import 'package:vrlizate_joystick/vrlizate_joystick.dart';

class _RealHttpOverrides extends HttpOverrides {}

Uint8List binaryPose(int sequence, {int buttons = 0, double? x, double? y}) =>
    const VrRemoteBinaryCodec().encodePose(
      VrRemotePoseFrame(
        sequence: sequence,
        senderTimestampMicroseconds: sequence * 16000,
        orientation: vm.Quaternion.identity(),
        buttonsBitset: buttons,
        touchX: x,
        touchY: y,
      ),
    );

Future<void> waitUntil(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 3));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for the controller state.');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late VrRemoteControllerService service;
  final sockets = <WebSocket>[];

  Uri endpoint({String? token}) => Uri(
    scheme: 'ws',
    host: '127.0.0.1',
    port: service.serverPort!,
    queryParameters: token == null ? null : {'token': token},
  );

  Future<WebSocket> connect() async {
    // Flutter's widget binding replaces HttpClient; these are real loopback
    // protocol tests, so restore the normal client just for the connection.
    final socket = await HttpOverrides.runWithHttpOverrides(
      () => WebSocket.connect(endpoint(token: service.sessionToken).toString()),
      _RealHttpOverrides(),
    );
    socket.listen((_) {});
    sockets.add(socket);
    await waitUntil(() => service.isConnected);
    return socket;
  }

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    service = VrRemoteControllerService(
      inputTimeout: const Duration(milliseconds: 200),
      watchdogInterval: const Duration(milliseconds: 10),
    );
    expect(await service.startServer(port: 0), isTrue);
  });

  tearDown(() async {
    service.dispose();
    for (final socket in sockets) {
      await socket.close();
    }
    sockets.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  test(
    'only explicit finite control increments receiver passthrough revision',
    () async {
      final socket = await connect();
      expect(service.latestState.passthroughCommandRevision, 0);
      socket.add(
        jsonEncode({
          'sequence': 1,
          'passthroughMix': .65,
          'passthroughCommand': true,
          'passthroughCommandRevision': 9999,
        }),
      );
      await waitUntil(() => service.latestState.passthroughMix == .65);
      expect(service.latestState.passthroughCommandRevision, 0);
      socket.add(
        jsonEncode({
          'type': 'vrlizate.passthrough',
          'passthroughMix': .65,
          'spatialHudVisible': true,
        }),
      );
      await waitUntil(() => service.latestState.spatialHudVisible);
      expect(service.latestState.passthroughCommandRevision, 0);
      for (final expected in [1, 2]) {
        socket.add(
          jsonEncode({
            'type': 'vrlizate.passthrough',
            'passthroughMix': .65,
            'passthroughCommand': true,
          }),
        );
        await waitUntil(
          () => service.latestState.passthroughCommandRevision == expected,
        );
      }
      socket.add(
        jsonEncode({'sequence': 2, 'passthroughMix': .65, 'btnX': true}),
      );
      await waitUntil(() => service.latestState.btnX);
      expect(service.latestState.passthroughCommandRevision, 2);
      socket.add(
        jsonEncode({
          'type': 'vrlizate.passthrough',
          'passthroughMix': null,
          'passthroughCommand': true,
          'spatialHudVisible': false,
        }),
      );
      await waitUntil(() => !service.latestState.spatialHudVisible);
      expect(service.latestState.passthroughCommandRevision, 2);
    },
  );

  test(
    'HUD, safety release and reconnect preserve but never generate a command',
    () async {
      var socket = await connect();
      socket.add(jsonEncode({'sequence': 1, 'btnA': true}));
      await waitUntil(() => service.latestState.btnA);
      service.setPassthroughMix(.65);
      expect(service.latestState.passthroughCommandRevision, 1);
      service.setSpatialHudVisible(true);
      expect(service.latestState.passthroughCommandRevision, 1);
      await waitUntil(() => service.latestState.isNeutralized);
      expect(service.latestState.passthroughCommandRevision, 1);
      await socket.close();
      await waitUntil(() => !service.isConnected);
      socket = await connect();
      expect(service.latestState.passthroughCommandRevision, 1);
      socket.add(jsonEncode({'sequence': 1, 'passthroughMix': .65}));
      await waitUntil(() => !service.latestState.isNeutralized);
      expect(service.latestState.passthroughCommandRevision, 1);
      service.setPassthroughMix(.65);
      expect(service.latestState.passthroughCommandRevision, 2);
      service.setPassthroughMix(double.nan);
      expect(service.latestState.passthroughCommandRevision, 2);
    },
  );

  test(
    'binary and handheld state copies retain the receiver action revision',
    () async {
      service.setPassthroughMix(.65);
      service.setLocalHandheldActive(true);
      service.emitLocalHandheldState(
        RemoteControllerState(
          orientation: vm.Quaternion.identity(),
          btnA: true,
        ),
      );
      expect(service.latestState.passthroughCommandRevision, 1);
      expect(service.latestState.passthroughMix, .65);
      service.setLocalHandheldActive(false);
      final socket = await connect();
      socket.add(binaryPose(1));
      await waitUntil(() => service.telemetry.acceptedStates >= 2);
      expect(service.latestState.passthroughCommandRevision, 1);
      expect(service.latestState.passthroughMix, .65);
    },
  );

  test('button remapping preserves passthrough command and its value', () {
    final input = RemoteControllerState(
      orientation: vm.Quaternion.identity(),
      btnA: true,
      passthroughMix: .65,
      passthroughCommandRevision: 7,
      spatialHudVisible: true,
      searchQuery: 'retained',
      feetConfidence: .3,
    );
    final mapped = const VrButtonMapping(
      swapConfirmCancel: true,
    ).applyToState(input);
    expect(mapped.btnB, isTrue);
    expect(mapped.passthroughCommandRevision, 7);
    expect(mapped.passthroughMix, .65);
    expect(mapped.spatialHudVisible, isTrue);
    expect(mapped.searchQuery, 'retained');
    expect(mapped.feetConfidence, .3);
  });

  test(
    'controller visibility survives timeout and repeats without toggling',
    () async {
      final socket = await connect();
      expect(service.latestState.controllerVisible, isTrue);
      socket.add(
        jsonEncode({'sequence': 1, 'controllerVisible': false, 'btnA': true}),
      );
      await waitUntil(() => service.latestState.btnA);
      expect(service.latestState.controllerVisible, isFalse);
      socket.add(jsonEncode({'sequence': 2, 'controllerVisible': false}));
      await waitUntil(() => !service.latestState.btnA);
      expect(service.latestState.controllerVisible, isFalse);
      await waitUntil(() => service.latestState.isNeutralized);
      expect(service.latestState.controllerVisible, isFalse);
      socket.add(jsonEncode({'sequence': 3, 'controllerVisible': false}));
      await waitUntil(() => !service.latestState.isNeutralized);
      expect(service.latestState.controllerVisible, isFalse);
      socket.add(jsonEncode({'sequence': 4, 'controllerVisible': true}));
      await waitUntil(() => service.latestState.controllerVisible);
    },
  );

  test(
    'visibility validates boolean strictly and ignores stale snapshots',
    () async {
      final socket = await connect();
      for (final value in [null, 0, 1, 'false', <Object>[]]) {
        socket.add(
          jsonEncode({'sequence': 1, 'controllerVisible': value, 'btnA': true}),
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(service.latestState.btnA, isFalse);
      expect(service.latestState.controllerVisible, isTrue);
      socket.add(jsonEncode({'sequence': 2, 'controllerVisible': false}));
      await waitUntil(() => !service.latestState.controllerVisible);
      socket.add(jsonEncode({'sequence': 1, 'controllerVisible': true}));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(service.latestState.controllerVisible, isFalse);
    },
  );

  test(
    'new controller resets visibility while legacy snapshots default visible',
    () async {
      final first = await connect();
      first.add(jsonEncode({'sequence': 1, 'controllerVisible': false}));
      await waitUntil(() => !service.latestState.controllerVisible);
      await first.close();
      await waitUntil(() => !service.isConnected);
      expect(service.latestState.controllerVisible, isFalse);
      final second = await connect();
      expect(service.latestState.controllerVisible, isTrue);
      second.add(jsonEncode({'sequence': 1, 'btnA': true}));
      await waitUntil(() => service.latestState.btnA);
      expect(service.latestState.controllerVisible, isTrue);
      second.add(jsonEncode({'sequence': 2, 'controllerVisible': false}));
      await waitUntil(() => !service.latestState.controllerVisible);
    },
  );

  test('publishes the bound port and a per-service random pairing secret', () {
    final url = Uri.parse(service.serverUrl!);
    expect(url.port, service.serverPort);
    expect(url.queryParameters['token'], service.sessionToken);
    expect(base64Url.decode(service.sessionToken), hasLength(24));
    final other = VrRemoteControllerService();
    expect(other.sessionToken, isNot(service.sessionToken));
    other.dispose();
  });

  test(
    'driving JSON preserves axes, clamps ranges and neutralizes on pause',
    () async {
      final socket = await connect();
      socket.add(
        jsonEncode({
          'sequence': 0,
          'mode': 'driving',
          'steering': -0.7,
          'drivingTilt': -0.45,
          'throttle': 0.6,
          'brake': 0.2,
          'motionAvailable': true,
          'btnR': true,
          'btnL': true,
        }),
      );
      await waitUntil(
        () => service.latestState.mode == RemoteControllerMode.driving,
      );
      expect(service.latestState.steering, -0.7);
      expect(service.latestState.drivingTilt, -0.45);
      expect(service.latestState.throttle, 0.6);
      expect(service.latestState.brake, 0.2);
      expect(service.latestState.motionAvailable, isTrue);
      expect(service.latestState.btnA, isFalse);
      expect(service.latestState.btnR && service.latestState.btnL, isTrue);
      socket.add(
        jsonEncode({
          'sequence': 1,
          'mode': 'driving',
          'steering': 3,
          'drivingTilt': 2,
          'motionAvailable': true,
          'throttle': 2,
          'brake': -1,
        }),
      );
      await waitUntil(() => service.latestState.steering == 1);
      expect(service.latestState.throttle, 1);
      expect(service.latestState.drivingTilt, 1);
      expect(service.latestState.brake, 0);
      socket.add(
        jsonEncode({
          'sequence': 2,
          'mode': 'driving',
          'drivingPaused': true,
          'steering': 1,
          'drivingTilt': -1,
          'motionAvailable': true,
          'throttle': 1,
          'brake': 1,
        }),
      );
      await waitUntil(() => service.latestState.drivingPaused);
      expect(service.latestState.steering, 0);
      expect(service.latestState.drivingTilt, 0);
      expect(service.latestState.throttle, 0);
      expect(service.latestState.brake, 0);
      socket.add(
        jsonEncode({
          'sequence': 3,
          'mode': 'driving',
          'drivingTilt': 1,
          'motionAvailable': false,
        }),
      );
      await waitUntil(() => !service.latestState.drivingPaused);
      expect(service.latestState.drivingTilt, 0);
    },
  );

  test(
    'driving timeout releases pedals and legacy states default to zero',
    () async {
      final socket = await connect();
      socket.add(
        jsonEncode({
          'sequence': 0,
          'mode': 'driving',
          'throttle': 1,
          'drivingTilt': .8,
          'motionAvailable': true,
        }),
      );
      await waitUntil(() => service.latestState.throttle == 1);
      expect(service.latestState.drivingTilt, .8);
      await waitUntil(() => service.latestState.drivingPaused);
      expect(service.latestState.throttle, 0);
      expect(service.latestState.drivingTilt, 0);
      socket.add(
        jsonEncode({'sequence': 1, 'btnA': true, 'steering': 1, 'throttle': 1}),
      );
      await waitUntil(() => service.latestState.btnA);
      expect(service.latestState.mode, RemoteControllerMode.joystick);
      expect(service.latestState.steering, 0);
      expect(service.latestState.throttle, 0);
      expect(service.latestState.drivingPaused, isFalse);
      expect(service.latestState.motionAvailable, isFalse);
      expect(service.latestState.drivingTilt, 0);
    },
  );

  test(
    'malformed driving fields cannot mutate accepted state or sequence',
    () async {
      final socket = await connect();
      socket.add(
        jsonEncode({'sequence': 0, 'mode': 'driving', 'steering': 0.4}),
      );
      await waitUntil(() => service.latestState.steering == 0.4);
      for (final invalid in [
        '"steering":1e400',
        '"drivingTilt":1e400',
        '"drivingTilt":"1"',
        '"throttle":"1"',
        '"brake":false',
        '"drivingPaused":1',
        '"motionAvailable":"true"',
      ]) {
        socket.add('{"sequence":1,"mode":"driving",$invalid}');
      }
      // Same sequence remains legal only if every preceding malformed frame
      // was rejected before mutating the accepted sequence.
      socket.add(
        jsonEncode({'sequence': 1, 'mode': 'driving', 'steering': -0.4}),
      );
      await waitUntil(() => service.latestState.steering == -0.4);
      expect(service.latestState.throttle, 0);
      expect(service.latestState.brake, 0);
    },
  );

  test('rejects missing and incorrect token before accepting input', () async {
    for (final token in [null, 'incorrect']) {
      await expectLater(
        HttpOverrides.runWithHttpOverrides(
          () => WebSocket.connect(endpoint(token: token).toString()),
          _RealHttpOverrides(),
        ),
        throwsA(isA<WebSocketException>()),
      );
    }
    expect(service.isConnected, isFalse);
    final socket = await connect();
    socket.add(jsonEncode({'sequence': 0, 'btnA': true, 'stickX': 2.0}));
    await waitUntil(() => service.latestState.btnA);
    expect(service.latestState.stickX, 1.0);
    expect(service.isConnected, isTrue);
  });

  test(
    'disconnect releases held buttons and locomotion and invalidates pose',
    () async {
      final socket = await connect();
      socket.add(
        jsonEncode({
          'sequence': 0,
          'btnA': true,
          'btnGrip': true,
          'stickY': 1.0,
        }),
      );
      await waitUntil(() => service.latestState.btnA);
      expect(service.predictOrientationTo(vm.Quaternion.identity()), isTrue);

      await socket.close();
      await waitUntil(() => !service.isConnected);
      expect(service.latestState.btnA, isFalse);
      expect(service.latestState.isTriggerPressed, isFalse);
      expect(service.latestState.btnGrip, isFalse);
      expect(service.latestState.stickY, 0.0);
      expect(service.predictOrientationTo(vm.Quaternion.identity()), isFalse);
    },
  );

  test(
    'silence neutralizes input even while the WebSocket stays open',
    () async {
      final socket = await connect();
      socket.add(jsonEncode({'sequence': 0, 'btnB': true, 'stickX': -1.0}));
      await waitUntil(() => service.latestState.btnB);
      await waitUntil(() => !service.latestState.btnB);
      expect(service.isConnected, isTrue);
      expect(service.latestState.stickX, 0.0);
      expect(service.predictOrientationTo(vm.Quaternion.identity()), isFalse);

      socket.add(jsonEncode({'sequence': 1, 'stickX': 0.5}));
      await waitUntil(() => service.latestState.stickX == 0.5);
    },
  );

  test(
    'a replacement socket accepts sequence zero and survives the old close',
    () async {
      final oldSocket = await connect();
      oldSocket.add(jsonEncode({'sequence': 100, 'btnA': true}));
      await waitUntil(() => service.latestState.btnA);
      final replacement = await connect();
      await waitUntil(() => !service.latestState.btnA);
      replacement.add(jsonEncode({'sequence': 0, 'btnB': true}));
      await waitUntil(() => service.latestState.btnB);
      await oldSocket.close();
      expect(service.isConnected, isTrue);
      expect(service.latestState.btnB, isTrue);
      replacement.add(
        jsonEncode({'sequence': 1, 'btnB': false, 'btnGrip': true}),
      );
      await waitUntil(() => service.latestState.btnGrip);
    },
  );

  test(
    'old and malformed packets cannot replay buttons or poison accepted state',
    () async {
      final received = <RemoteControllerState>[];
      final subscription = service.onState.listen(received.add);
      addTearDown(subscription.cancel);
      final socket = await connect();
      socket.add(jsonEncode({'sequence': 10, 'stickX': 0.25}));
      await waitUntil(() => service.latestState.stickX == 0.25);

      socket.add(jsonEncode({'sequence': 9, 'btnA': true}));
      socket.add(jsonEncode({'sequence': 10, 'btnA': true}));
      socket.add(jsonEncode({'btnA': true}));
      socket.add('{"sequence":11,"stickX":1e999,"btnA":true}');
      socket.add(jsonEncode({'sequence': 11, 'wx': 1e30, 'btnA': true}));
      socket.add(
        jsonEncode({
          'sequence': 11,
          'qx': 0,
          'qy': 0,
          'qz': 0,
          'qw': 0,
          'btnA': true,
        }),
      );
      socket.add(jsonEncode({'sequence': -1, 'btnA': true}));
      socket.add('[]');
      socket.add(jsonEncode({'sequence': 11, 'btnGrip': true, 'stickX': 0.75}));
      await waitUntil(() => service.latestState.btnGrip);
      expect(service.latestState.btnA, isFalse);
      expect(received.any((state) => state.btnA), isFalse);
      expect(service.latestState.stickX, 0.75);
      expect(service.latestState.orientation.length, closeTo(1, 1e-6));
    },
  );

  test(
    'oversized input disconnects and releases the active controller',
    () async {
      final socket = await connect();
      socket.add(jsonEncode({'sequence': 0, 'btnA': true}));
      await waitUntil(() => service.latestState.btnA);
      socket.add('x' * 4097);
      await waitUntil(() => !service.isConnected);
      expect(service.latestState.btnA, isFalse);
    },
  );

  test('packet floods are bounded and cannot leave movement active', () async {
    final socket = await connect();
    for (var sequence = 0; sequence < 241; sequence++) {
      socket.add(jsonEncode({'sequence': sequence, 'stickY': 1.0}));
    }
    await waitUntil(() => !service.isConnected);
    expect(service.latestState.stickY, 0.0);
  });

  test(
    'stop and disposal close active sockets without late stream writes',
    () async {
      final socket = await connect();
      socket.add(jsonEncode({'sequence': 0, 'btnA': true}));
      await waitUntil(() => service.latestState.btnA);
      service.stop();
      expect(service.latestState.btnA, isFalse);
      expect(service.isConnected, isFalse);
      expect(service.serverUrl, isNull);
      expect(service.serverPort, isNull);
      service.dispose();
      service.dispose();
      await socket.close();
      expect(await service.startServer(port: 0), isFalse);
    },
  );

  test(
    'stop during startup does not resurrect the listener or beacon',
    () async {
      final starting = VrRemoteControllerService();
      final start = starting.startServer(port: 0);
      starting.stop();
      expect(await start, isFalse);
      expect(starting.isRunning, isFalse);
      expect(starting.serverPort, isNull);
      starting.dispose();
    },
  );

  test(
    'rim intent is optional, independent of speed, and safely released',
    () async {
      final socket = await connect();
      socket.add(jsonEncode({'sequence': 1, 'stickX': .5, 'moveAtEdge': true}));
      await waitUntil(() => service.latestState.moveAtEdge == true);
      expect(service.latestState.stickX, .5);
      socket.add(
        jsonEncode({'sequence': 2, 'stickX': .4, 'moveAtEdge': false}),
      );
      await waitUntil(() => service.latestState.stickX == .4);
      expect(service.latestState.moveAtEdge, isFalse);
      socket.add(jsonEncode({'sequence': 3, 'stickX': .6}));
      await waitUntil(() => service.latestState.stickX == .6);
      expect(service.latestState.moveAtEdge, isNull);
      socket.add(jsonEncode({'sequence': 4, 'stickX': .5, 'moveAtEdge': true}));
      await waitUntil(() => service.latestState.moveAtEdge == true);
      await waitUntil(() => service.latestState.isNeutralized);
      expect(service.latestState.moveAtEdge, isNot(isTrue));
      expect(service.latestState.stickX, 0);
    },
  );

  test('rim intent rejects nonboolean state snapshots', () async {
    final socket = await connect();
    final received = <RemoteControllerState>[];
    final subscription = service.onState.listen(received.add);
    addTearDown(subscription.cancel);
    for (final invalid in [null, 1, 'true']) {
      socket.add(
        jsonEncode({'sequence': 1, 'moveAtEdge': invalid, 'btnA': true}),
      );
    }
    socket.add(jsonEncode({'sequence': 1, 'btnX': true}));
    await waitUntil(() => service.latestState.btnX);
    expect(received.any((state) => state.btnA), isFalse);
  });

  test('parses dual stick look yaw/pitch rates and recenter signals', () async {
    final socket = await connect();
    socket.add(
      jsonEncode({
        'sequence': 1,
        'stickX': -0.5,
        'stickY': 0.8,
        'turnRate': 0.65,
        'pitchRate': -0.4,
        'laserX': 0.35,
        'laserY': -0.75,
        'laserSlideActive': true,
        'recenter': true,
      }),
    );
    await waitUntil(() => service.latestState.turnRate == 0.65);
    expect(service.latestState.stickX, -0.5);
    expect(service.latestState.stickY, 0.8);
    expect(service.latestState.turnRate, 0.65);
    expect(service.latestState.pitchRate, -0.4);
    expect(service.latestState.laserX, 0.35);
    expect(service.latestState.laserY, -0.75);
    expect(service.latestState.laserSlideActive, isTrue);
    expect(service.latestState.recenter, isTrue);

    // Alternative packet keys (lookX / lookY / aimX / aimY)
    socket.add(
      jsonEncode({
        'sequence': 2,
        'lookX': 0.25,
        'lookY': 0.5,
        'aimX': -0.15,
        'aimY': 0.9,
        'recenter': false,
      }),
    );
    await waitUntil(() => service.latestState.turnRate == 0.25);
    expect(service.latestState.turnRate, 0.25);
    expect(service.latestState.pitchRate, 0.5);
    expect(service.latestState.laserX, -0.15);
    expect(service.latestState.laserY, 0.9);
    expect(service.latestState.recenter, isFalse);
    expect(service.latestState.laserSlideActive, isFalse);
  });

  test('A, L, R and explicit trigger remain independent', () async {
    final socket = await connect();
    socket.add(jsonEncode({'sequence': 0, 'btnL': true}));
    await waitUntil(() => service.latestState.btnL);
    expect(service.latestState.btnA, isFalse);
    expect(service.latestState.isTriggerPressed, isFalse);

    socket.add(jsonEncode({'sequence': 1, 'btnR': true}));
    await waitUntil(() => service.latestState.btnR);
    expect(service.latestState.btnA, isFalse);
    expect(service.latestState.btnL, isFalse);
    expect(service.latestState.isTriggerPressed, isTrue);

    socket.add(jsonEncode({'sequence': 2, 'btnA': true}));
    await waitUntil(() => service.latestState.btnA);
    expect(service.latestState.btnR, isFalse);
    expect(service.latestState.isTriggerPressed, isFalse);

    socket.add(jsonEncode({'sequence': 3, 'trigger': true}));
    await waitUntil(() => service.latestState.isTriggerPressed);
    expect(service.latestState.btnA, isFalse);
    expect(service.latestState.btnR, isFalse);
  });

  test('new axes and aliases reject nonfinite and nonnumeric values', () async {
    final received = <RemoteControllerState>[];
    final subscription = service.onState.listen(received.add);
    addTearDown(subscription.cancel);
    final socket = await connect();
    socket.add(jsonEncode({'sequence': 0}));
    for (final key in [
      'turn',
      'turnRate',
      'lookX',
      'pitchRate',
      'lookPitch',
      'lookY',
      'laserX',
      'laserY',
      'aimX',
      'aimY',
    ]) {
      for (final invalid in ['1e999', '-1e999', '"invalid"', 'true']) {
        socket.add('{"sequence":1,"$key":$invalid,"btnA":true}');
      }
    }
    for (final invalid in ['null', '1', '"true"']) {
      socket.add('{"sequence":1,"laserSlideActive":$invalid,"btnA":true}');
    }
    socket.add(jsonEncode({'sequence': 1, 'btnGrip': true}));
    await waitUntil(() => service.latestState.btnGrip);
    expect(received.any((state) => state.btnA), isFalse);
  });

  test(
    'shoulder packets remain independent across old snapshots and overlay capture',
    () async {
      final socket = await connect();
      socket.add(jsonEncode({'sequence': 0, 'btnZL': true, 'btnZR': true}));
      await waitUntil(
        () => service.latestState.btnZL && service.latestState.btnZR,
      );
      expect(service.latestState.btnL, isFalse);
      expect(service.latestState.btnR, isFalse);
      expect(service.latestState.isTriggerPressed, isFalse);

      service.setSystemOverlayCapture(true);
      service.setSystemOverlayCapture(false);
      socket.add(jsonEncode({'sequence': 1, 'btnZR': true}));
      await waitUntil(
        () => service.rawLatestState.btnZR && !service.rawLatestState.btnZL,
      );
      expect(service.latestState.btnZR, isFalse);

      socket.add(jsonEncode({'sequence': 2, 'btnL': true}));
      await waitUntil(() => service.rawLatestState.btnL);
      socket.add(jsonEncode({'sequence': 3}));
      await waitUntil(() => !service.rawLatestState.btnL);
      expect(service.latestState.btnZL, isFalse);
      expect(service.latestState.btnZR, isFalse);

      socket.add(jsonEncode({'sequence': 4, 'btnZR': true}));
      await waitUntil(() => service.latestState.btnZR);
      await waitUntil(() => service.latestState.isNeutralized);
      expect(service.latestState.btnZR, isFalse);
    },
  );

  test(
    'watchdog releases the active center pad, buttons, and both sticks',
    () async {
      final socket = await connect();
      socket.add(
        jsonEncode({
          'sequence': 0,
          'laserSlideActive': true,
          'btnL': true,
          'btnR': true,
          'btnX': true,
          'btnY': true,
          'stickX': 0.8,
          'lookX': -0.6,
        }),
      );
      await waitUntil(() => service.latestState.laserSlideActive);
      expect(service.latestState.laserX, 0);
      await waitUntil(() => !service.latestState.laserSlideActive);
      final neutral = service.latestState;
      expect(
        neutral.btnL || neutral.btnR || neutral.btnX || neutral.btnY,
        isFalse,
      );
      expect(neutral.isTriggerPressed, isFalse);
      expect(neutral.stickX, 0);
      expect(neutral.lookX, 0);
    },
  );

  test(
    'binary pose preserves full stick endpoints and trigger is not A',
    () async {
      final socket = await connect();
      socket.add(binaryPose(0, buttons: 1, x: 1.0, y: 0.5));
      await waitUntil(() => service.latestState.isTriggerPressed);
      expect(service.latestState.btnA, isFalse);
      expect(service.latestState.stickX, 1.0);
      expect(service.latestState.stickY, 0);
      expect(service.latestState.mode, RemoteControllerMode.joystick);
      expect(service.latestState.laserSlideActive, isFalse);
      socket.add(binaryPose(1, buttons: 4, x: 1.0, y: 1.0));
      await waitUntil(() => service.latestState.btnA);
      expect(service.latestState.isTriggerPressed, isFalse);
      expect(service.latestState.stickX, 1.0);
      expect(service.latestState.stickY, 1.0);
      socket.add(binaryPose(2, buttons: 16));
      await waitUntil(() => service.latestState.btnGrip);
      expect(service.latestState.stickX, 0);
      expect(service.latestState.stickY, 0);
    },
  );

  test(
    'binary wrap accepts release and rejects stale and duplicate frames',
    () async {
      final socket = await connect();
      socket.add(binaryPose(65535, buttons: 1));
      await waitUntil(() => service.latestState.isTriggerPressed);
      socket.add(binaryPose(65536));
      await waitUntil(() => !service.latestState.isTriggerPressed);
      final received = <RemoteControllerState>[];
      final subscription = service.onState.listen(received.add);
      addTearDown(subscription.cancel);
      for (final sequence in [65536, 65535, 32768]) {
        socket.add(binaryPose(sequence, buttons: 4));
      }
      socket.add(binaryPose(65537, buttons: 16));
      await waitUntil(() => service.latestState.btnGrip);
      expect(received.any((state) => state.btnA), isFalse);
      expect(service.isConnected, isTrue);
    },
  );

  test('oversized binary pose closes the socket and releases input', () async {
    final socket = await connect();
    socket.add(binaryPose(0, buttons: 1));
    await waitUntil(() => service.latestState.isTriggerPressed);
    socket.add(Uint8List(8192)..setRange(0, 28, binaryPose(1, buttons: 1)));
    await waitUntil(() => !service.isConnected);
    expect(service.latestState.isTriggerPressed, isFalse);
  });

  test(
    'a connection cannot switch format to reset replay protection',
    () async {
      final received = <RemoteControllerState>[];
      final subscription = service.onState.listen(received.add);
      addTearDown(subscription.cancel);
      final socket = await connect();
      socket.add(binaryPose(0, buttons: 16));
      await waitUntil(() => service.latestState.btnGrip);
      socket.add(jsonEncode({'sequence': 100, 'btnA': true}));
      socket.add(binaryPose(1, buttons: 8));
      await waitUntil(() => service.latestState.btnB);
      expect(received.any((state) => state.btnA), isFalse);

      final replacement = await connect();
      replacement.add(jsonEncode({'sequence': 0, 'btnX': true}));
      await waitUntil(() => service.latestState.btnX);
      replacement.add(binaryPose(1, buttons: 4));
      replacement.add(jsonEncode({'sequence': 1, 'btnY': true}));
      await waitUntil(() => service.latestState.btnY);
      expect(received.any((state) => state.btnA), isFalse);
    },
  );

  test(
    'setDesktopBridgeState preserves topologyMode and deduplicates repeated updates',
    () async {
      final outbound = <String>[];
      final fakeLink = _RecordingLink(outbound);
      expect(
        service.attachControllerLink(
          fakeLink,
          sessionToken: service.sessionToken,
        ),
        isTrue,
      );
      const bridgeState = VrDesktopBridgeState(
        revision: 1,
        stationConnected: true,
        stationName: 'VRlizate Dock Station',
        castOffloadedToDesktop: true,
        visionOffloadedToDesktop: true,
        recommendedJoystickHz: 120,
        deskClearanceMeters: 1.42,
        topologyMode: 'hybridSplitCompute',
        substituteGyroWithPcVision: true,
      );
      for (var i = 0; i < 10; i++) {
        service.setDesktopBridgeState(bridgeState);
      }
      final bridgeMessages = outbound
          .where((m) => m.contains(VrDesktopBridgeState.messageType))
          .toList();
      expect(bridgeMessages.length, 1);
      expect(service.desktopBridgeState?.topologyMode, 'hybridSplitCompute');
      expect(service.desktopBridgeState?.substituteGyroWithPcVision, isTrue);
    },
  );

  test(
    'vrlizate.music control message emits on onMusicCommand without disrupting state',
    () async {
      final commands = <String>[];
      final sub = service.onMusicCommand.listen(commands.add);
      addTearDown(sub.cancel);
      final socket = await connect();
      socket.add(
        jsonEncode({
          'type': 'vrlizate.music',
          'action': 'toggle',
        }),
      );
      await waitUntil(() => commands.length == 1);
      expect(commands.single, 'toggle');
    },
  );
}

class _RecordingLink implements VrControllerLink {
  _RecordingLink(this.sent);

  final List<String> sent;
  final _incoming = const Stream<Object?>.empty();
  bool _open = true;

  @override
  Stream<Object?> get messages => _incoming;

  @override
  bool get isOpen => _open;

  @override
  void add(Object data) {
    if (data is String) sent.add(data);
  }

  @override
  Future<void> close([int? code, String? reason]) async {
    _open = false;
  }
}
